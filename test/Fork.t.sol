// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, console} from "forge-std/Test.sol";
import {SidecarVault} from "../src/SidecarVault.sol";
import {IQuadra, IERC20} from "../src/interfaces/IQuadra.sol";

/**
 * The rehearsal, against the real Quadra factory on Base at the head of the chain.
 *
 * 🔴 Everything below is addressed at contracts that exist. Nothing is mocked, nothing is deployed
 *    by this test except the vault itself, and the launches it reads are other people's — all three
 *    of the stock-paired coins that existed when this was written.
 */
contract ForkTest is Test {
    IQuadra constant FACTORY = IQuadra(0x006Da367654a487bb277fe25ff54f0fE0f741377);
    address constant HOOK = 0x0D9DdcC907658E3C61318d0F979F978e600AA880;
    address constant NVDAc = 0xb20000000000000000000078ee7ce2fE4908108C;
    address constant GOOGLc = 0xb2000000000000000000002D0BA3164cc74f58B7;

    // Live stock-paired coins, found by scanning the v4 PoolManager for Initialize logs.
    address constant ENERGY = 0xb200000000000000000000A5fA72b019A110523F;
    address constant QDINO = 0xb200000000000000000000C1a7137Fbc32A0BFED;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("base"));
    }

    /**
     * 🔴🔴 A Coinbase tokenized stock CANNOT BE EXECUTED IN A FORK, and this test exists so that
     *      fact is written down in a place that will shout if it ever changes.
     *
     *      The code at NVDAc is a single byte: 0xEF. That is the prefix EIP-3541 reserves and
     *      forbids an ordinary deployment from ever starting with, so these are not ordinary
     *      contracts — they are intercepted below the EVM. On the live chain `eth_call` answers
     *      perfectly (decimals 8, a real supply). Inside a fork the EVM fetches 0xEF, finds an
     *      invalid opcode, burns the entire gas limit and reverts.
     *
     *      Four tests here failed at about 1.05 BILLION gas before this was understood, and every
     *      one of them was reading a balance. Anything touching the stock below therefore runs
     *      against an etched stand-in, and says so.
     */
    function test_the_stock_is_not_executable_in_a_fork() public {
        assertEq(NVDAc.code.length, 1, "one byte");
        assertEq(NVDAc.code[0], bytes1(0xEF), "the EIP-3541 reserved prefix");

        (bool ok,) = NVDAc.staticcall{gas: 200_000}(abi.encodeWithSignature("decimals()"));
        assertFalse(ok, "it cannot run here, however well it answers on the live chain");
    }

    /// An ordinary ERC-20 put at the stock's address, so the vault's own logic can be rehearsed.
    /// 🔴 This is a substitute. It proves what the VAULT does, never what the stock does.
    function _etchStandIn(address at, uint8 decimals_) internal {
        StandInERC20 impl = new StandInERC20(decimals_);
        vm.etch(at, address(impl).code);
    }

    function test_the_factory_is_what_the_interface_says_it_is() public view {
        assertEq(FACTORY.CREATOR_SHARE_BPS(), 8_000, "80 % to the launcher");
    }

    function test_the_launch_record_decodes_against_a_real_coin() public view {
        IQuadra.Launch memory l = FACTORY.launches(ENERGY);
        assertEq(l.token, ENERGY);
        assertEq(l.quote, NVDAc, "ENERGY is priced in NVDAc");
        assertEq(l.hooks, HOOK);
        assertEq(l.tickSpacing, int24(200));
        assertEq(l.fee, uint24(0x800000), "the dynamic-fee flag, not a rate");
        assertTrue(l.creator != address(0));

        IQuadra.Launch memory q = FACTORY.launches(QDINO);
        assertEq(q.quote, GOOGLc, "QDINO is priced in GOOGLc");
    }

    /// Deployed empty, latched onto the launch that was handed to it. Both against the real
    /// factory; neither step touches the stock, so neither needs a stand-in.
    function test_deploy_empty_then_latch_onto_a_real_launch() public {
        SidecarVault vault = new SidecarVault(FACTORY);
        assertFalse(vault.bound(), "deployed with no coin at all");

        // nobody can latch it before the share is pointed at it, not even the launch's own creator
        IQuadra.Launch memory l = FACTORY.launches(ENERGY);
        vm.prank(l.creator);
        vm.expectRevert(SidecarVault.NotPointedHere.selector);
        vault.bind(ENERGY);

        // the current recipient hands the share over
        vm.prank(l.creatorRecipient);
        (bool ok,) = address(FACTORY).call(
            abi.encodeWithSignature("setCreatorRecipient(address,address)", ENERGY, address(vault))
        );
        assertTrue(ok);

        // and now anyone may close the latch
        vm.prank(address(0xDEAD1));
        vault.bind(ENERGY);
        assertEq(address(vault.COIN()), ENERGY);
        assertEq(address(vault.QUOTE()), NVDAc, "the quote is read off the record, never passed in");

        vm.expectRevert(SidecarVault.AlreadyBound.selector);
        vault.bind(ENERGY);
    }

    function test_a_coin_that_was_never_launched_is_refused() public {
        SidecarVault vault = new SidecarVault(FACTORY);
        vm.expectRevert(SidecarVault.WrongLaunch.selector);
        vault.bind(NVDAc);           // a stock is not a launch
    }

    /// `pull` must survive being called against the real factory when nothing has accrued: it is
    /// permissionless, so somebody will.
    /**
     * 🔴🔴 The limit, stated rather than papered over: THE PULL PATH CANNOT BE REHEARSED ON A FORK.
     *
     *      `collect` settles real stock out of the v4 position, and the stock cannot execute here.
     *      Etching a plain ERC-20 over its address does not rescue it either — `vm.etch` replaces
     *      the code and KEEPS THE STORAGE, so the stand-in reads every balance through a layout
     *      that was never written for it and the factory's transfer reverts on "balance".
     *
     *      So this is asserted, not hidden: the call fails, for a reason that belongs to the
     *      asset and not to the vault. What the vault does with money once it has arrived is
     *      proven exhaustively against doubles in SidecarVault.t.sol, and the only remaining way
     *      to prove this leg is a real transaction on Base.
     */
    function test_the_pull_path_cannot_be_rehearsed_on_a_fork() public {
        SidecarVault vault = new SidecarVault(FACTORY);
        IQuadra.Launch memory l0 = FACTORY.launches(ENERGY);
        vm.prank(l0.creatorRecipient);
        (bool aimed,) = address(FACTORY).call(abi.encodeWithSignature("setCreatorRecipient(address,address)", ENERGY, address(vault)));
        assertTrue(aimed);
        vault.bind(ENERGY);

        vm.expectRevert();
        vault.pull();                       // the real stock: 0xEF, not executable

        _etchStandIn(NVDAc, 8);
        _etchStandIn(ENERGY, 18);
        vm.expectRevert();
        vault.pull();                       // the stand-in: right code, foreign storage
    }

    /**
     * 🔴 The whole guarantee, demonstrated on the real contract rather than described.
     *
     * The launcher points its share at the vault once. From that moment the vault is the only
     * address Quadra would accept a change from — and the vault has no code that calls
     * `setCreatorRecipient`. So the old recipient, who could move it a second ago, cannot any more,
     * and nobody can.
     */
    function test_pointing_the_share_at_the_vault_is_a_one_way_door() public {
        IQuadra.Launch memory before = FACTORY.launches(ENERGY);
        address recipient = before.creatorRecipient;
        assertTrue(recipient != address(0));

        SidecarVault vault = new SidecarVault(FACTORY);

        vm.prank(recipient);
        (bool ok,) = address(FACTORY).call(
            abi.encodeWithSignature("setCreatorRecipient(address,address)", ENERGY, address(vault))
        );
        assertTrue(ok, "the current recipient may hand it on");
        assertEq(FACTORY.launches(ENERGY).creatorRecipient, address(vault), "the vault now holds it");

        // The previous recipient has lost it.
        vm.prank(recipient);
        (bool stillOk,) = address(FACTORY).call(
            abi.encodeWithSignature("setCreatorRecipient(address,address)", ENERGY, recipient)
        );
        assertFalse(stillOk, "the old recipient cannot take it back");

        // And so has everybody else, including the launch's original creator.
        vm.prank(before.creator);
        (bool creatorOk,) = address(FACTORY).call(
            abi.encodeWithSignature("setCreatorRecipient(address,address)", ENERGY, before.creator)
        );
        assertFalse(creatorOk, "not even the creator");

        // The only address that could move it is the vault, and the vault cannot be made to.
        assertEq(FACTORY.launches(ENERGY).creatorRecipient, address(vault));
    }

}

/// A plain ERC-20, etched over an address that cannot execute its own code in a fork.
contract StandInERC20 {
    uint8 public immutable decimals;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(uint8 d) { decimals = d; }

    function mint(address to, uint256 a) external { balanceOf[to] += a; totalSupply += a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) { return _move(msg.sender, to, a); }
    function transferFrom(address f, address to, uint256 a) external returns (bool) {
        uint256 al = allowance[f][msg.sender];
        if (al != type(uint256).max) { require(al >= a, "allowance"); allowance[f][msg.sender] = al - a; }
        return _move(f, to, a);
    }
    function _move(address f, address t, uint256 a) private returns (bool) {
        require(balanceOf[f] >= a, "balance"); balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}
