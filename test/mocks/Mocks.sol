// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {EtherBlade} from "../../src/EtherBlade.sol";

/// @dev Receiver that tries to re-enter mintBlade / trainBlade from onERC721Received.
///      The flags are true ONLY if the call reverted with the exact expected error.
contract ReentrantReceiver {
    EtherBlade public immutable blade;
    bool public mintReentryBlocked;
    bool public trainReentryBlocked;

    constructor(EtherBlade _blade) {
        blade = _blade;
    }

    function mint() external payable {
        blade.mintBlade{value: msg.value}();
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        uint256 price = blade.i_mintPrice();
        try blade.mintBlade{value: price}() {}
        catch (bytes memory reason) {
            // re-entering mintBlade must hit the reentrancy guard (not some other revert)
            mintReentryBlocked = bytes4(reason) == ReentrancyGuard.ReentrancyGuardReentrantCall.selector;
        }
        // the blade was just minted, so training must be blocked by the cooldown
        try blade.trainBlade{value: blade.i_trainingBaseCost()}(tokenId) {}
        catch (bytes memory reason) {
            trainReentryBlocked = bytes4(reason) == EtherBlade.EtherBlade__TrainingCooldownActive.selector;
        }
        return this.onERC721Received.selector;
    }

    receive() external payable {}
}

/// @dev Contract without onERC721Received: _safeMint to it must revert.
contract NonReceiver {
    function mint(EtherBlade blade) external payable {
        blade.mintBlade{value: msg.value}();
    }
}

/// @dev Contract owner that cannot receive ETH (no receive/fallback): withdraw must fail cleanly.
contract RejectingOwner {
    function accept(EtherBlade blade) external {
        blade.acceptOwnership();
    }

    function callWithdraw(EtherBlade blade) external {
        blade.withdraw();
    }
}
