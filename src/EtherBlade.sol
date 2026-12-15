// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "openzeppelin-contracts/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "openzeppelin-contracts/contracts/utils/introspection/IERC165.sol";
import {IERC4906} from "openzeppelin-contracts/contracts/interfaces/IERC4906.sol";
import {ERC2981} from "openzeppelin-contracts/contracts/token/common/ERC2981.sol";
import {Ownable, Ownable2Step} from "openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Base64} from "openzeppelin-contracts/contracts/utils/Base64.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

/// @title EtherBlade: 100% on-chain dynamic GameFi weapon NFT
/// @notice Fully on-chain SVG art + Base64 JSON metadata. Blades level up by paying a
///         level-scaled ETH fee and waiting a cooldown. Supports ERC-4906 (metadata refresh)
///         and ERC-2981 (royalties).
/// @dev Educational / portfolio project. Get an independent audit before mainnet use with real value.
contract EtherBlade is ERC721, ERC2981, IERC4906, Ownable2Step, Pausable, ReentrancyGuard {
    using Strings for uint256;

    // =============================================================
    //                           ERRORS
    // =============================================================
    error EtherBlade__TokenDoesNotExist();
    error EtherBlade__NotAuthorized();
    error EtherBlade__MaxLevelReached();
    error EtherBlade__TrainingCooldownActive(uint256 timeRemaining);
    error EtherBlade__MaxSupplyReached();
    error EtherBlade__MaxPerWalletReached();
    error EtherBlade__IncorrectPayment(uint256 expected, uint256 sent);
    error EtherBlade__NothingToWithdraw();
    error EtherBlade__WithdrawFailed();
    error EtherBlade__RenounceDisabled();
    error EtherBlade__InvalidConfig();
    error EtherBlade__RoyaltyTooHigh();

    // =============================================================
    //                      STRUCTS & CONSTANTS
    // =============================================================
    /// @dev Packed into a single storage slot (4 + 4 + 8 = 16 bytes used of 32).
    struct BladeStats {
        uint32 level;
        uint32 attackPower;
        uint64 lastTrained;
    }

    uint32 public constant MAX_LEVEL = 100;
    uint32 public constant BASE_ATTACK = 10;
    uint32 public constant ATTACK_PER_LEVEL = 15;
    uint64 public constant TRAINING_COOLDOWN = 1 hours;
    /// @notice Per-minter cap. Soft limit only: one person can still use many wallets.
    uint256 public constant MAX_PER_WALLET = 10;
    /// @dev ERC-4906 interface id (OZ v5.4 ships the interface but no ERC721 extension that advertises it).
    bytes4 private constant ERC4906_INTERFACE_ID = 0x49064906;
    uint96 public constant DEFAULT_ROYALTY_BPS = 500; // 5%
    uint96 public constant MAX_ROYALTY_BPS = 1000; // 10% hard cap for owner changes

    uint256 public immutable i_mintPrice;
    uint256 public immutable i_maxSupply;
    /// @dev Training cost for a blade at level L is `i_trainingBaseCost * L`.
    uint256 public immutable i_trainingBaseCost;

    // =============================================================
    //                      STATE VARIABLES
    // =============================================================
    uint256 private s_tokenCounter; // next token id (1-based)
    mapping(uint256 tokenId => BladeStats) private s_tokenIdToStats;
    mapping(address minter => uint256 count) private s_mintedBy;

    // =============================================================
    //                           EVENTS
    // =============================================================
    event BladeMinted(address indexed owner, uint256 indexed tokenId);
    event BladeLeveledUp(uint256 indexed tokenId, uint32 newLevel, uint32 newAttackPower);
    event Withdrawn(address indexed to, uint256 amount);

    // MetadataUpdate / BatchMetadataUpdate are declared in IERC4906

    // =============================================================
    //                        CONSTRUCTOR
    // =============================================================
    constructor(uint256 mintPrice, uint256 maxSupply, uint256 trainingBaseCost)
        ERC721("EtherBlade On-Chain", "EBLADE")
        Ownable(msg.sender)
    {
        if (maxSupply == 0) revert EtherBlade__InvalidConfig();
        i_mintPrice = mintPrice;
        i_maxSupply = maxSupply;
        i_trainingBaseCost = trainingBaseCost;
        s_tokenCounter = 1;
        _setDefaultRoyalty(msg.sender, DEFAULT_ROYALTY_BPS);
    }

    // =============================================================
    //                      GAMEPLAY FUNCTIONS
    // =============================================================

    /// @notice Mints a new Level 1 EtherBlade. `msg.value` must equal the mint price exactly.
    function mintBlade() external payable nonReentrant whenNotPaused {
        uint256 tokenId = s_tokenCounter;
        if (tokenId > i_maxSupply) revert EtherBlade__MaxSupplyReached();
        if (msg.value != i_mintPrice) revert EtherBlade__IncorrectPayment(i_mintPrice, msg.value);
        if (s_mintedBy[msg.sender] >= MAX_PER_WALLET) revert EtherBlade__MaxPerWalletReached();

        // Effects
        s_tokenCounter = tokenId + 1;
        unchecked {
            s_mintedBy[msg.sender]++;
        }
        s_tokenIdToStats[tokenId] =
            BladeStats({level: 1, attackPower: BASE_ATTACK, lastTrained: uint64(block.timestamp)});

        emit BladeMinted(msg.sender, tokenId);

        // Interaction last: _safeMint calls onERC721Received on contract receivers.
        _safeMint(msg.sender, tokenId);
    }

    /// @notice Trains a blade (owner or approved operator). Costs `getTrainingCost(tokenId)` exactly.
    function trainBlade(uint256 tokenId) external payable whenNotPaused {
        address tokenOwner = _ownerOf(tokenId);
        if (tokenOwner == address(0)) revert EtherBlade__TokenDoesNotExist();
        if (!_isAuthorized(tokenOwner, msg.sender, tokenId)) revert EtherBlade__NotAuthorized();

        BladeStats storage stats = s_tokenIdToStats[tokenId];
        uint32 level = stats.level;
        if (level >= MAX_LEVEL) revert EtherBlade__MaxLevelReached();

        uint64 timePassed = uint64(block.timestamp) - stats.lastTrained;
        if (timePassed < TRAINING_COOLDOWN) {
            revert EtherBlade__TrainingCooldownActive(TRAINING_COOLDOWN - timePassed);
        }

        uint256 cost = i_trainingBaseCost * level;
        if (msg.value != cost) revert EtherBlade__IncorrectPayment(cost, msg.value);

        uint32 newLevel = level + 1;
        uint32 newAttack = stats.attackPower + ATTACK_PER_LEVEL;
        stats.level = newLevel;
        stats.attackPower = newAttack;
        stats.lastTrained = uint64(block.timestamp);

        emit BladeLeveledUp(tokenId, newLevel, newAttack);
        emit MetadataUpdate(tokenId); // ERC-4906
    }

    // =============================================================
    //                    DYNAMIC SVG & METADATA
    // =============================================================

    function _getBladeTier(uint32 level)
        internal
        pure
        returns (string memory bladeColor, string memory glowColor, string memory rankTitle)
    {
        if (level < 10) return ("#C0C0C0", "#808080", "Novice");
        if (level < 20) return ("#00E5FF", "#0088FF", "Adept");
        return ("#FFD700", "#FF4500", "Legendary");
    }

    function _buildSVG(uint32 level) internal pure returns (string memory) {
        (string memory bladeColor, string memory glowColor, string memory rankTitle) = _getBladeTier(level);

        // Built in 3 chunks to avoid "stack too deep" without needing viaIR.
        string memory head = string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400" width="100%" height="100%">',
            '<rect width="400" height="400" fill="#0A0A1A"/>',
            '<defs><filter id="glow"><feGaussianBlur stdDeviation="6" result="coloredBlur"/>',
            '<feMerge><feMergeNode in="coloredBlur"/><feMergeNode in="SourceGraphic"/></feMerge></filter></defs>'
        );

        string memory blade = string.concat(
            '<path d="M200 40 L215 260 L200 280 L185 260 Z" fill="',
            bladeColor,
            '" filter="url(#glow)"/>',
            '<path d="M200 40 L200 270" stroke="',
            glowColor,
            '" stroke-width="3"/>'
        );

        string memory hilt = string.concat(
            '<rect x="160" y="275" width="80" height="12" rx="4" fill="#555"/>',
            '<rect x="193" y="287" width="14" height="50" rx="2" fill="#333"/>',
            '<circle cx="200" cy="345" r="10" fill="',
            bladeColor,
            '"/>'
        );

        string memory label = string.concat(
            '<text x="200" y="375" text-anchor="middle" fill="#FFF" font-family="monospace" font-size="16" font-weight="bold">',
            rankTitle,
            " | Level ",
            uint256(level).toString(),
            "</text></svg>"
        );

        return string.concat(head, blade, hilt, label);
    }

    /// @notice Raw SVG for a token, based on its current level.
    function generateSVG(uint256 tokenId) public view returns (string memory) {
        if (_ownerOf(tokenId) == address(0)) revert EtherBlade__TokenDoesNotExist();
        return _buildSVG(s_tokenIdToStats[tokenId].level);
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (_ownerOf(tokenId) == address(0)) revert EtherBlade__TokenDoesNotExist();

        BladeStats memory stats = s_tokenIdToStats[tokenId];
        (,, string memory rankTitle) = _getBladeTier(stats.level);

        string memory imageURI =
            string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(_buildSVG(stats.level))));

        string memory attributes = string.concat(
            '[{"trait_type": "Rank", "value": "',
            rankTitle,
            '"}, {"trait_type": "Level", "value": ',
            uint256(stats.level).toString(),
            '}, {"trait_type": "Attack Power", "value": ',
            uint256(stats.attackPower).toString(),
            "}]"
        );

        bytes memory jsonBytes = abi.encodePacked(
            '{"name": "EtherBlade #',
            tokenId.toString(),
            '", "description": "100% On-Chain Dynamic GameFi Weapon that levels up through smart contract interactions.", "attributes": ',
            attributes,
            ', "image": "',
            imageURI,
            '"}'
        );

        return string.concat("data:application/json;base64,", Base64.encode(jsonBytes));
    }

    // =============================================================
    //                      OWNER CONTROLS
    // =============================================================

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    /// @notice Sends the whole ETH balance (mint + training fees) to the owner.
    function withdraw() external onlyOwner nonReentrant {
        uint256 balance = address(this).balance;
        if (balance == 0) revert EtherBlade__NothingToWithdraw();

        address to = owner();
        emit Withdrawn(to, balance);
        (bool success,) = payable(to).call{value: balance}("");
        if (!success) revert EtherBlade__WithdrawFailed();
    }

    /// @notice Updates the default ERC-2981 royalty (capped at MAX_ROYALTY_BPS).
    function setDefaultRoyalty(address receiver, uint96 feeBps) external onlyOwner {
        if (feeBps > MAX_ROYALTY_BPS) revert EtherBlade__RoyaltyTooHigh();
        _setDefaultRoyalty(receiver, feeBps);
    }

    /// @dev Disabled: renouncing would permanently lock withdraw/pause/royalty control.
    function renounceOwnership() public pure override {
        revert EtherBlade__RenounceDisabled();
    }

    // =============================================================
    //                      VIEW FUNCTIONS
    // =============================================================

    function getStats(uint256 tokenId) external view returns (BladeStats memory) {
        if (_ownerOf(tokenId) == address(0)) revert EtherBlade__TokenDoesNotExist();
        return s_tokenIdToStats[tokenId];
    }

    /// @notice ETH required for the next training of `tokenId` (reverts at max level).
    function getTrainingCost(uint256 tokenId) external view returns (uint256) {
        if (_ownerOf(tokenId) == address(0)) revert EtherBlade__TokenDoesNotExist();
        uint32 level = s_tokenIdToStats[tokenId].level;
        if (level >= MAX_LEVEL) revert EtherBlade__MaxLevelReached();
        return i_trainingBaseCost * level;
    }

    function getMintedCount(address minter) external view returns (uint256) {
        return s_mintedBy[minter];
    }

    function totalSupply() external view returns (uint256) {
        return s_tokenCounter - 1;
    }

    function getTokenCounter() external view returns (uint256) {
        return s_tokenCounter;
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC2981, IERC165) returns (bool) {
        return interfaceId == ERC4906_INTERFACE_ID || super.supportsInterface(interfaceId);
    }
}
