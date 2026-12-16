// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {SidecarVault} from "../src/SidecarVault.sol";
import {IQuadra, IERC20} from "../src/interfaces/IQuadra.sol";

/**
 * Deploys the vault, and stops.
 *
 * 🔴 It deliberately does NOT call `setCreatorRecipient`. That call is the irreversible one — the
 *    moment it lands, the fee destination can never be moved again by anyone — so it is not
 *    something a script should do on the way past. It prints the exact command and leaves it to a
 *    human who has read the address back.
 */
contract Deploy is Script {
    IQuadra constant FACTORY = IQuadra(0x006Da367654a487bb277fe25ff54f0fE0f741377);

    function run() external {
        address coin = vm.envAddress("COIN");

        IQuadra.Launch memory l = FACTORY.launches(coin);
        require(l.token == coin, "that coin was never launched on this factory");
        console.log("coin            ", coin);
        console.log("quote (stock)   ", l.quote);
        console.log("creatorRecipient", l.creatorRecipient);

        vm.startBroadcast();
        SidecarVault vault = new SidecarVault(FACTORY, IERC20(coin));
        vm.stopBroadcast();

        console.log("");
        console.log("SidecarVault    ", address(vault));
        console.log("");
        console.log("Nothing is pointed at it yet. To hand the 80 percent share over - ONCE, FOREVER -");
        console.log("the CURRENT recipient must send:");
        console.log("");
        console.log("  cast send %s \\", address(FACTORY));
        console.log('    "setCreatorRecipient(address,address)" \\');
        console.log("    %s %s \\", coin, address(vault));
        console.log("    --rpc-url base --private-key $PK");
        console.log("");
        console.log("After that call no address on earth can move it, including this one.");
    }
}
