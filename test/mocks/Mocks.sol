// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {EtherBlade} from "../../src/EtherBlade.sol";

/// @dev Receiver that tries to re-enter mintBlade / trainBlade from onERC721Received.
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
        catch {
            mintReentryBlocked = true;
        }
        // cooldown (just minted) must also block training
        try blade.trainBlade{value: blade.i_trainingBaseCost()}(tokenId) {}
        catch {
            trainReentryBlocked = true;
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
