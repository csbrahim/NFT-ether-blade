// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {EtherBlade} from "../../src/EtherBlade.sol";

contract EtherBladeHandler is Test {
    EtherBlade public immutable blade;
    address public immutable contractOwner;
    uint256 public immutable mintPrice;

    address[] public players;
    uint256 public constant NUM_PLAYERS = 3;

    uint256 public ghost_minted;
    uint256 public ghost_trained;
    uint256 public ghost_trainRevenue;
    uint256 public ghost_withdrawn;

    constructor(EtherBlade _blade) {
        blade = _blade;
        contractOwner = _blade.owner();
        mintPrice = _blade.i_mintPrice();

        for (uint256 i = 0; i < NUM_PLAYERS; i++) {
            address player = makeAddr(string.concat("player", vm.toString(i)));
            players.push(player);
            vm.deal(player, 1000 ether);
        }
    }

    function mintBlade(uint256 playerSeed) external {
        address player = players[playerSeed % NUM_PLAYERS];
        vm.prank(player);
        try blade.mintBlade{value: mintPrice}() {
            ghost_minted++;
        } catch {}
    }

    /// @dev Always trains as the real owner with the exact cost, so success paths are exercised.
    function trainBlade(uint256 tokenSeed, uint256 timeWarp) external {
        if (ghost_minted == 0) return;
        _train(bound(tokenSeed, 1, ghost_minted), bound(timeWarp, 1 hours, 10 days));
    }

    /// @dev Pushes one blade towards MAX_LEVEL to exercise the level cap.
    function trainMany(uint256 tokenSeed, uint256 times) external {
        if (ghost_minted == 0) return;
        uint256 tokenId = bound(tokenSeed, 1, ghost_minted);
        times = bound(times, 1, 120);
        for (uint256 i = 0; i < times; i++) {
            _train(tokenId, 1 hours);
        }
    }

    function transferBlade(uint256 tokenSeed, uint256 toSeed) external {
        if (ghost_minted == 0) return;
        uint256 tokenId = bound(tokenSeed, 1, ghost_minted);
        address from = blade.ownerOf(tokenId);
        address to = players[toSeed % NUM_PLAYERS];
        vm.prank(from);
        blade.transferFrom(from, to, tokenId);
    }

    function withdraw() external {
        uint256 bal = address(blade).balance;
        if (bal == 0) return;
        vm.prank(contractOwner);
        blade.withdraw();
        ghost_withdrawn += bal;
    }

    /// @dev The owner repeatedly tries to renounce: it must always revert.
    ///      Without this, the "owner never renounced" invariant would be vacuous.
    function tryRenounce() external {
        vm.prank(contractOwner);
        try blade.renounceOwnership() {} catch {}
    }

    function _train(uint256 tokenId, uint256 warpBy) internal {
        vm.warp(block.timestamp + warpBy);
        address tokenOwner = blade.ownerOf(tokenId);
        uint256 cost = blade.i_trainingBaseCost() * blade.getStats(tokenId).level;
        vm.prank(tokenOwner);
        try blade.trainBlade{value: cost}(tokenId) {
            ghost_trained++;
            ghost_trainRevenue += cost;
        } catch {}
    }
}

contract EtherBladeInvariantTest is StdInvariant, Test {
    // Small supply, but larger than MAX_PER_WALLET (10): both the supply cap and the
    // per-wallet cap can actually be reached by the 3 handler players.
    uint256 constant SMALL_SUPPLY = 15;
    address constant OWNER = address(0xA11CE);

    EtherBlade public blade;
    EtherBladeHandler public handler;

    function setUp() public {
        vm.prank(OWNER);
        blade = new EtherBlade(0.01 ether, SMALL_SUPPLY, 0.0005 ether);
        handler = new EtherBladeHandler(blade);
        targetContract(address(handler));
    }

    function invariant_SupplyNeverExceedsMax() public view {
        assertLe(blade.totalSupply(), SMALL_SUPPLY);
        assertEq(blade.totalSupply(), handler.ghost_minted());
    }

    function invariant_PerWalletCapNeverExceeded() public view {
        uint256 cap = blade.MAX_PER_WALLET();
        for (uint256 i = 0; i < handler.NUM_PLAYERS(); i++) {
            assertLe(blade.getMintedCount(handler.players(i)), cap);
        }
    }

    function invariant_EthAccounting() public view {
        uint256 expectedIn = handler.ghost_minted() * handler.mintPrice() + handler.ghost_trainRevenue();
        assertEq(address(blade).balance + handler.ghost_withdrawn(), expectedIn);
    }

    function invariant_StatsConsistent() public view {
        uint256 total = blade.totalSupply();
        uint256 sumLevelsMinusOne;
        for (uint256 i = 1; i <= total; i++) {
            EtherBlade.BladeStats memory s = blade.getStats(i);
            assertGe(s.level, 1);
            assertLe(s.level, blade.MAX_LEVEL());
            assertEq(s.attackPower, 10 + 15 * (uint256(s.level) - 1));
            sumLevelsMinusOne += s.level - 1;
        }
        assertEq(sumLevelsMinusOne, handler.ghost_trained());
    }

    function invariant_OwnerNeverRenounced() public view {
        assertEq(blade.owner(), OWNER);
    }
}
