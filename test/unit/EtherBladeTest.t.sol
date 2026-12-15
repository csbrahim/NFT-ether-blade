// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {EtherBlade} from "../../src/EtherBlade.sol";
import {DeployEtherBlade} from "../../script/DeployEtherBlade.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {ERC2981} from "openzeppelin-contracts/contracts/token/common/ERC2981.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {IERC721Errors} from "openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol";
import {Base64} from "openzeppelin-contracts/contracts/utils/Base64.sol";
import {ReentrantReceiver, NonReceiver, RejectingOwner} from "../mocks/Mocks.sol";

contract EtherBladeTest is Test {
    // Re-declared for vm.expectEmit
    event BladeMinted(address indexed owner, uint256 indexed tokenId);
    event BladeLeveledUp(uint256 indexed tokenId, uint32 newLevel, uint32 newAttackPower);
    event MetadataUpdate(uint256 _tokenId);
    event Withdrawn(address indexed to, uint256 amount);

    EtherBlade public blade;
    HelperConfig public helperConfig;

    address public owner;
    address public player = makeAddr("player");
    address public operator = makeAddr("operator");
    address public stranger = makeAddr("stranger");

    uint256 public mintPrice;
    uint256 public maxSupply;
    uint256 public trainBase;

    function setUp() public {
        DeployEtherBlade deployer = new DeployEtherBlade();
        (blade, helperConfig) = deployer.run();
        owner = blade.owner();

        HelperConfig.NetworkConfig memory cfg = helperConfig.getConfig();
        mintPrice = cfg.mintPrice;
        maxSupply = cfg.maxSupply;
        trainBase = cfg.trainingBaseCost;

        vm.deal(player, 10 ether);
        vm.deal(operator, 10 ether);
        vm.deal(stranger, 10 ether);
    }

    // ----------------------------- helpers -----------------------------

    function _mint(address who) internal returns (uint256 tokenId) {
        tokenId = blade.getTokenCounter();
        vm.prank(who);
        blade.mintBlade{value: mintPrice}();
    }

    /// @dev Warps past the cooldown and trains once, paying the exact cost, as `who`.
    function _train(address who, uint256 tokenId) internal {
        vm.warp(block.timestamp + 1 hours);
        uint256 cost = blade.getTrainingCost(tokenId);
        vm.prank(who);
        blade.trainBlade{value: cost}(tokenId);
    }

    function _levelUpTo(address who, uint256 tokenId, uint32 target) internal {
        while (blade.getStats(tokenId).level < target) {
            _train(who, tokenId);
        }
    }

    function _expectedURI(uint256 tokenId, string memory rank, uint256 level, uint256 attack)
        internal
        view
        returns (string memory)
    {
        string memory image =
            string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(blade.generateSVG(tokenId))));
        string memory json = string.concat(
            '{"name": "EtherBlade #',
            vm.toString(tokenId),
            '", "description": "100% On-Chain Dynamic GameFi Weapon that levels up through smart contract interactions.", "attributes": [{"trait_type": "Rank", "value": "',
            rank,
            '"}, {"trait_type": "Level", "value": ',
            vm.toString(level),
            '}, {"trait_type": "Attack Power", "value": ',
            vm.toString(attack),
            '}], "image": "',
            image,
            '"}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    // =============================================================
    //                       CONSTRUCTOR
    // =============================================================

    function test_InitialState() public view {
        assertEq(blade.name(), "EtherBlade On-Chain");
        assertEq(blade.symbol(), "EBLADE");
        assertEq(blade.getTokenCounter(), 1);
        assertEq(blade.totalSupply(), 0);
        assertEq(blade.i_mintPrice(), mintPrice);
        assertEq(blade.i_maxSupply(), maxSupply);
        assertEq(blade.i_trainingBaseCost(), trainBase);
    }

    function test_ConstructorRevertsOnZeroMaxSupply() public {
        vm.expectRevert(EtherBlade.EtherBlade__InvalidConfig.selector);
        new EtherBlade(mintPrice, 0, trainBase);
    }

    // =============================================================
    //                          MINT
    // =============================================================

    function test_Mint() public {
        vm.expectEmit(true, true, false, true, address(blade));
        emit BladeMinted(player, 1);

        uint256 id = _mint(player);

        assertEq(id, 1);
        assertEq(blade.ownerOf(1), player);
        assertEq(blade.getTokenCounter(), 2);
        assertEq(blade.totalSupply(), 1);
        assertEq(blade.getMintedCount(player), 1);
        assertEq(address(blade).balance, mintPrice);

        EtherBlade.BladeStats memory stats = blade.getStats(1);
        assertEq(stats.level, 1);
        assertEq(stats.attackPower, 10);
        assertEq(stats.lastTrained, uint64(block.timestamp));
    }

    function test_MintRevertsIfUnderpaid() public {
        vm.prank(player);
        vm.expectRevert(
            abi.encodeWithSelector(EtherBlade.EtherBlade__IncorrectPayment.selector, mintPrice, mintPrice - 1)
        );
        blade.mintBlade{value: mintPrice - 1}();
    }

    function test_MintRevertsIfOverpaid() public {
        vm.prank(player);
        vm.expectRevert(
            abi.encodeWithSelector(EtherBlade.EtherBlade__IncorrectPayment.selector, mintPrice, mintPrice + 1)
        );
        blade.mintBlade{value: mintPrice + 1}();
    }

    function test_MintRevertsWhenPaused() public {
        vm.prank(owner);
        blade.pause();

        vm.prank(player);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        blade.mintBlade{value: mintPrice}();
    }

    function test_MintRevertsAtMaxSupply() public {
        EtherBlade small = new EtherBlade(mintPrice, 2, trainBase);
        for (uint256 i = 0; i < 2; i++) {
            address p = makeAddr(string.concat("minter", vm.toString(i)));
            vm.deal(p, 1 ether);
            vm.prank(p);
            small.mintBlade{value: mintPrice}();
        }
        assertEq(small.totalSupply(), 2);

        vm.prank(player);
        vm.expectRevert(EtherBlade.EtherBlade__MaxSupplyReached.selector);
        small.mintBlade{value: mintPrice}();
    }

    function test_MintRevertsAtMaxPerWallet() public {
        uint256 cap = blade.MAX_PER_WALLET();
        for (uint256 i = 0; i < cap; i++) {
            _mint(player);
        }
        assertEq(blade.getMintedCount(player), cap);

        vm.prank(player);
        vm.expectRevert(EtherBlade.EtherBlade__MaxPerWalletReached.selector);
        blade.mintBlade{value: mintPrice}();
    }

    function test_MintToContractWithoutReceiverReverts() public {
        NonReceiver bad = new NonReceiver();
        vm.deal(address(bad), 1 ether);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(bad)));
        bad.mint{value: mintPrice}(blade);
    }

    function test_ReentrancyFromReceiverCallbackIsBlocked() public {
        ReentrantReceiver r = new ReentrantReceiver(blade);
        vm.deal(address(r), 1 ether);

        r.mint{value: mintPrice}();

        assertTrue(r.mintReentryBlocked(), "mint re-entry must be blocked");
        assertTrue(r.trainReentryBlocked(), "train in callback must be blocked by cooldown");
        assertEq(blade.totalSupply(), 1);
        assertEq(blade.ownerOf(1), address(r));
        assertEq(address(blade).balance, mintPrice);
    }

    function testFuzz_MintRequiresExactPayment(uint256 payment) public {
        payment = bound(payment, 0, 100 ether);
        vm.deal(player, payment);

        vm.prank(player);
        if (payment != mintPrice) {
            vm.expectRevert(
                abi.encodeWithSelector(EtherBlade.EtherBlade__IncorrectPayment.selector, mintPrice, payment)
            );
            blade.mintBlade{value: payment}();
        } else {
            blade.mintBlade{value: payment}();
            assertEq(blade.balanceOf(player), 1);
            assertEq(player.balance, 0);
        }
    }

    // =============================================================
    //                    TRAINING & COOLDOWN
    // =============================================================

    function test_TrainSuccess() public {
        _mint(player);
        vm.warp(block.timestamp + 1 hours);

        vm.expectEmit(true, false, false, true, address(blade));
        emit BladeLeveledUp(1, 2, 25);
        vm.expectEmit(false, false, false, true, address(blade));
        emit MetadataUpdate(1);

        vm.prank(player);
        blade.trainBlade{value: trainBase}(1);

        EtherBlade.BladeStats memory stats = blade.getStats(1);
        assertEq(stats.level, 2);
        assertEq(stats.attackPower, 25);
        assertEq(stats.lastTrained, uint64(block.timestamp));
        assertEq(address(blade).balance, mintPrice + trainBase);
    }

    function test_TrainCostScalesWithLevel() public {
        _mint(player);
        assertEq(blade.getTrainingCost(1), trainBase * 1);
        _train(player, 1);
        assertEq(blade.getTrainingCost(1), trainBase * 2);
        _train(player, 1);
        assertEq(blade.getTrainingCost(1), trainBase * 3);
    }

    function test_TrainRevertsIfIncorrectPayment() public {
        _mint(player);
        vm.warp(block.timestamp + 1 hours);

        vm.startPrank(player);
        vm.expectRevert(abi.encodeWithSelector(EtherBlade.EtherBlade__IncorrectPayment.selector, trainBase, 0));
        blade.trainBlade(1);

        vm.expectRevert(
            abi.encodeWithSelector(EtherBlade.EtherBlade__IncorrectPayment.selector, trainBase, trainBase + 1)
        );
        blade.trainBlade{value: trainBase + 1}(1);
        vm.stopPrank();
    }

    function test_TrainRevertsIfCooldownActive() public {
        _mint(player);

        vm.prank(player);
        vm.expectRevert(abi.encodeWithSelector(EtherBlade.EtherBlade__TrainingCooldownActive.selector, 1 hours));
        blade.trainBlade{value: trainBase}(1);
    }

    function test_CooldownReportsRemainingTimeAndEndsExactly() public {
        _mint(player);

        vm.warp(block.timestamp + 20 minutes);
        vm.prank(player);
        vm.expectRevert(abi.encodeWithSelector(EtherBlade.EtherBlade__TrainingCooldownActive.selector, 40 minutes));
        blade.trainBlade{value: trainBase}(1);

        vm.warp(block.timestamp + 40 minutes - 1);
        vm.prank(player);
        vm.expectRevert(abi.encodeWithSelector(EtherBlade.EtherBlade__TrainingCooldownActive.selector, 1));
        blade.trainBlade{value: trainBase}(1);

        vm.warp(block.timestamp + 1);
        vm.prank(player);
        blade.trainBlade{value: trainBase}(1);
        assertEq(blade.getStats(1).level, 2);
    }

    function test_CooldownRestartsAfterTraining() public {
        _mint(player);
        _train(player, 1);

        vm.prank(player);
        vm.expectRevert(abi.encodeWithSelector(EtherBlade.EtherBlade__TrainingCooldownActive.selector, 1 hours));
        blade.trainBlade{value: trainBase * 2}(1);
    }

    function test_TrainByApprovedOperator() public {
        _mint(player);
        vm.prank(player);
        blade.approve(operator, 1);

        _train(operator, 1);
        assertEq(blade.getStats(1).level, 2);
    }

    function test_TrainByApprovedForAll() public {
        _mint(player);
        vm.prank(player);
        blade.setApprovalForAll(operator, true);

        _train(operator, 1);
        assertEq(blade.getStats(1).level, 2);
    }

    function test_TrainRevertsIfNotAuthorized() public {
        _mint(player);
        vm.warp(block.timestamp + 1 hours);

        vm.prank(stranger);
        vm.expectRevert(EtherBlade.EtherBlade__NotAuthorized.selector);
        blade.trainBlade{value: trainBase}(1);
    }

    function test_TrainRevertsForNonExistentToken() public {
        vm.prank(player);
        vm.expectRevert(EtherBlade.EtherBlade__TokenDoesNotExist.selector);
        blade.trainBlade{value: trainBase}(999);
    }

    function test_TrainRevertsWhenPaused() public {
        _mint(player);
        vm.warp(block.timestamp + 1 hours);
        vm.prank(owner);
        blade.pause();

        vm.prank(player);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        blade.trainBlade{value: trainBase}(1);
    }

    function test_TrainRevertsWhenMaxLevelReached() public {
        _mint(player);
        for (uint256 i = 0; i < 99; i++) {
            _train(player, 1);
        }

        EtherBlade.BladeStats memory stats = blade.getStats(1);
        assertEq(stats.level, 100);
        assertEq(stats.attackPower, 10 + 15 * 99);

        vm.warp(block.timestamp + 1 hours);
        vm.prank(player);
        vm.expectRevert(EtherBlade.EtherBlade__MaxLevelReached.selector);
        blade.trainBlade{value: 0}(1);

        vm.expectRevert(EtherBlade.EtherBlade__MaxLevelReached.selector);
        blade.getTrainingCost(1);
    }

    function test_TotalTrainingCostToMaxLevel() public {
        _mint(player);
        uint256 balBefore = player.balance;
        for (uint256 i = 0; i < 99; i++) {
            _train(player, 1);
        }
        // sum_{L=1}^{99} L = 4950
        assertEq(balBefore - player.balance, trainBase * 4950);
    }

    function test_TransfersStillWorkWhenPaused() public {
        _mint(player);
        vm.prank(owner);
        blade.pause();

        vm.prank(player);
        blade.transferFrom(player, operator, 1);
        assertEq(blade.ownerOf(1), operator);
    }

    function testFuzz_StatsFormula(uint8 trains) public {
        uint256 n = bound(trains, 0, 99);
        _mint(player);
        for (uint256 i = 0; i < n; i++) {
            _train(player, 1);
        }
        EtherBlade.BladeStats memory s = blade.getStats(1);
        assertEq(s.level, 1 + n);
        assertEq(s.attackPower, 10 + 15 * n);
    }

    // =============================================================
    //                   VIEWS / URI / VISUAL TIERS
    // =============================================================

    function test_ViewsRevertForNonExistentToken() public {
        vm.expectRevert(EtherBlade.EtherBlade__TokenDoesNotExist.selector);
        blade.tokenURI(999);
        vm.expectRevert(EtherBlade.EtherBlade__TokenDoesNotExist.selector);
        blade.generateSVG(999);
        vm.expectRevert(EtherBlade.EtherBlade__TokenDoesNotExist.selector);
        blade.getStats(999);
        vm.expectRevert(EtherBlade.EtherBlade__TokenDoesNotExist.selector);
        blade.getTrainingCost(999);
    }

    function test_TokenURIExactContent_Novice() public {
        _mint(player);
        assertEq(blade.tokenURI(1), _expectedURI(1, "Novice", 1, 10));
    }

    function test_TokenURIExactContent_Adept() public {
        _mint(player);
        _levelUpTo(player, 1, 10);
        assertEq(blade.tokenURI(1), _expectedURI(1, "Adept", 10, 145));
    }

    function test_TokenURIExactContent_Legendary() public {
        _mint(player);
        _levelUpTo(player, 1, 20);
        assertEq(blade.tokenURI(1), _expectedURI(1, "Legendary", 20, 295));
    }

    function test_TokenURIHasJsonDataUriPrefix() public {
        _mint(player);
        string memory uri = blade.tokenURI(1);
        assertTrue(vm.contains(uri, "data:application/json;base64,"));
        assertEq(vm.indexOf(uri, "data:application/json;base64,"), 0);
    }

    function test_TierBoundaries_Svg() public {
        _mint(player);

        // Level 1: Novice / silver
        string memory svg = blade.generateSVG(1);
        assertTrue(vm.contains(svg, "#C0C0C0"));
        assertTrue(vm.contains(svg, "Novice | Level 1<"));

        // Level 9: still Novice
        _levelUpTo(player, 1, 9);
        svg = blade.generateSVG(1);
        assertTrue(vm.contains(svg, "#C0C0C0"));
        assertTrue(vm.contains(svg, "Novice | Level 9<"));
        assertFalse(vm.contains(svg, "#00E5FF"));

        // Level 10: Adept / cyan
        _train(player, 1);
        svg = blade.generateSVG(1);
        assertTrue(vm.contains(svg, "#00E5FF"));
        assertTrue(vm.contains(svg, "#0088FF"));
        assertTrue(vm.contains(svg, "Adept | Level 10<"));
        assertFalse(vm.contains(svg, "#C0C0C0"));

        // Level 19: still Adept
        _levelUpTo(player, 1, 19);
        assertTrue(vm.contains(blade.generateSVG(1), "Adept | Level 19<"));

        // Level 20: Legendary / gold
        _train(player, 1);
        svg = blade.generateSVG(1);
        assertTrue(vm.contains(svg, "#FFD700"));
        assertTrue(vm.contains(svg, "#FF4500"));
        assertTrue(vm.contains(svg, "Legendary | Level 20<"));
        assertFalse(vm.contains(svg, "#00E5FF"));
    }

    // =============================================================
    //                      OWNER CONTROLS
    // =============================================================

    function test_PauseUnpause() public {
        vm.prank(owner);
        blade.pause();
        assertTrue(blade.paused());

        vm.prank(owner);
        blade.unpause();
        assertFalse(blade.paused());
        _mint(player); // works again
    }

    function test_PauseUnpauseOnlyOwner() public {
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        blade.pause();
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        blade.unpause();
        vm.stopPrank();
    }

    function test_Withdraw() public {
        _mint(player);
        _train(player, 1);
        uint256 total = mintPrice + trainBase;
        uint256 ownerBefore = owner.balance;

        vm.expectEmit(true, false, false, true, address(blade));
        emit Withdrawn(owner, total);
        vm.prank(owner);
        blade.withdraw();

        assertEq(address(blade).balance, 0);
        assertEq(owner.balance, ownerBefore + total);
    }

    function test_WithdrawOnlyOwner() public {
        _mint(player);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        blade.withdraw();
    }

    function test_WithdrawRevertsWhenEmpty() public {
        vm.prank(owner);
        vm.expectRevert(EtherBlade.EtherBlade__NothingToWithdraw.selector);
        blade.withdraw();
    }

    function test_WithdrawRevertsIfOwnerCannotReceiveEth() public {
        RejectingOwner bad = new RejectingOwner();
        vm.prank(owner);
        blade.transferOwnership(address(bad));
        bad.accept(blade);
        assertEq(blade.owner(), address(bad));

        _mint(player);

        vm.expectRevert(EtherBlade.EtherBlade__WithdrawFailed.selector);
        bad.callWithdraw(blade);
        assertEq(address(blade).balance, mintPrice); // funds untouched
    }

    function test_RenounceOwnershipDisabled() public {
        vm.prank(owner);
        vm.expectRevert(EtherBlade.EtherBlade__RenounceDisabled.selector);
        blade.renounceOwnership();
        assertEq(blade.owner(), owner);
    }

    function test_TwoStepOwnershipTransfer() public {
        address newOwner = makeAddr("newOwner");

        vm.prank(owner);
        blade.transferOwnership(newOwner);
        assertEq(blade.owner(), owner);
        assertEq(blade.pendingOwner(), newOwner);

        // pending owner has no powers yet
        vm.prank(newOwner);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, newOwner));
        blade.pause();

        vm.prank(newOwner);
        blade.acceptOwnership();
        assertEq(blade.owner(), newOwner);

        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, owner));
        blade.pause();
    }

    // =============================================================
    //                  ROYALTIES & INTERFACES
    // =============================================================

    function test_DefaultRoyalty() public {
        _mint(player);
        (address receiver, uint256 amount) = blade.royaltyInfo(1, 1 ether);
        assertEq(receiver, owner);
        assertEq(amount, 0.05 ether);
    }

    function test_OwnerCanSetRoyaltyWithinCap() public {
        address r = makeAddr("royaltyReceiver");
        vm.prank(owner);
        blade.setDefaultRoyalty(r, 1000);

        (address receiver, uint256 amount) = blade.royaltyInfo(1, 1 ether);
        assertEq(receiver, r);
        assertEq(amount, 0.1 ether);
    }

    function test_SetRoyaltyRevertsAboveCap() public {
        vm.prank(owner);
        vm.expectRevert(EtherBlade.EtherBlade__RoyaltyTooHigh.selector);
        blade.setDefaultRoyalty(owner, 1001);
    }

    function test_SetRoyaltyRevertsForZeroReceiver() public {
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(ERC2981.ERC2981InvalidDefaultRoyaltyReceiver.selector, address(0)));
        blade.setDefaultRoyalty(address(0), 500);
    }

    function test_SetRoyaltyOnlyOwner() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        blade.setDefaultRoyalty(stranger, 500);
    }

    function test_SupportsInterface() public view {
        assertTrue(blade.supportsInterface(0x01ffc9a7)); // ERC-165
        assertTrue(blade.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(blade.supportsInterface(0x5b5e139f)); // ERC-721 Metadata
        assertTrue(blade.supportsInterface(0x49064906)); // ERC-4906
        assertTrue(blade.supportsInterface(0x2a55205a)); // ERC-2981
        assertFalse(blade.supportsInterface(0xffffffff));
        assertFalse(blade.supportsInterface(0x12345678));
    }
}
