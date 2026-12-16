// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {SidecarVault} from "../src/SidecarVault.sol";
import {IQuadra} from "../src/interfaces/IQuadra.sol";

/**
 * Deploys the vault empty, and stops.
 *
 * 🔴 The deployer gets NOTHING. There is no owner, no admin and no privileged role anywhere in
 *    SidecarVault, so the key that sends this transaction has no more power over the result than
 *    a stranger does. That is also why a throwaway key is fine here.
 *
 * 🔴 It does not call setCreatorRecipient and it does not call bind. Those two are the
 *    irreversible pair, and they belong to a human who has read the address back.
 */
contract Deploy is Script {
    IQuadra constant FACTORY = IQuadra(0x006Da367654a487bb277fe25ff54f0fE0f741377);

    function run() external {
        vm.startBroadcast();
        SidecarVault vault = new SidecarVault(FACTORY);
        vm.stopBroadcast();

        console.log("SidecarVault ", address(vault));
        console.log("bound        ", vault.bound());
        console.log("");
        console.log("Next, after SIDECAR is launched on Quadra, in this order:");
        console.log("  1. the launcher hands the fee share over - this cannot be undone:");
        console.log("     cast send %s \\", address(FACTORY));
        console.log('       "setCreatorRecipient(address,address)" $COIN %s', address(vault));
        console.log("  2. anyone closes the latch:");
        console.log('     cast send %s "bind(address)" $COIN', address(vault));
        console.log("");
        console.log("bind() only accepts a coin whose creatorRecipient is already this vault,");
        console.log("so step 2 cannot be aimed anywhere else and cannot happen twice.");
    }
}
