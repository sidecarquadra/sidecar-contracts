// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";

interface IHook {
    function startFee() external view returns (uint24);
    function window() external view returns (uint32);
    function FEE_LOW() external view returns (uint24);
    function FEE_HIGH() external view returns (uint24);
}

interface IFactory {
    function CREATOR_SHARE_BPS() external view returns (uint16);
    function REFERRER_SHARE_BPS() external view returns (uint16);
    function TOTAL_SUPPLY() external view returns (uint256);
    function TICK_SPACING() external view returns (int24);
}

/**
 * 🔴 docs/chain.json is what the diagrams are drawn from. This forks Base and asserts every value
 *    in it against the live contracts, so a figure cannot quietly go stale: if Quadra ever changes
 *    a constant, this test fails before anyone notices the picture is wrong.
 *
 *    The values are repeated here on purpose. A test that read the same file it is checking would
 *    agree with itself and prove nothing.
 */
contract ConstantsTest is Test {
    IFactory constant FACTORY = IFactory(0x006Da367654a487bb277fe25ff54f0fE0f741377);
    IHook constant HOOK = IHook(0x0D9DdcC907658E3C61318d0F979F978e600AA880);

    function setUp() public { vm.createSelectFork(vm.rpcUrl("base")); }

    function test_docs_chain_json_still_matches_the_chain() public view {
        assertEq(FACTORY.CREATOR_SHARE_BPS(), 8_000, "creatorShareBps");
        assertEq(FACTORY.REFERRER_SHARE_BPS(), 500, "referrerShareBps");
        assertEq(FACTORY.TOTAL_SUPPLY(), 1e27, "totalSupply");
        assertEq(FACTORY.TICK_SPACING(), int24(200), "tickSpacing");

        assertEq(HOOK.startFee(), uint24(500_000), "startFeePpm");
        assertEq(HOOK.window(), uint32(15), "windowSeconds");
        assertEq(HOOK.FEE_LOW(), uint24(10_000), "feeLowPpm");
        assertEq(HOOK.FEE_HIGH(), uint24(30_000), "feeHighPpm");
    }
}
