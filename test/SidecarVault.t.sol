// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, console} from "forge-std/Test.sol";
import {SidecarVault} from "../src/SidecarVault.sol";
import {IQuadra, IERC20} from "../src/interfaces/IQuadra.sol";

// ───────────────────────────────────────────────────────────────── doubles

contract Token {
    string public symbol;
    uint8 public decimals;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory s, uint8 d) { symbol = s; decimals = d; }

    function mint(address to, uint256 a) external { balanceOf[to] += a; totalSupply += a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) { return _move(msg.sender, to, a); }
    function transferFrom(address f, address to, uint256 a) external returns (bool) {
        uint256 al = allowance[f][msg.sender];
        if (al != type(uint256).max) { require(al >= a, "allowance"); allowance[f][msg.sender] = al - a; }
        return _move(f, to, a);
    }
    function _move(address f, address t, uint256 a) private returns (bool) {
        require(balanceOf[f] >= a, "balance");
        balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}

/// A stand-in for LaunchFactoryV3 that behaves the way the verified source does: `collect` is
/// permissionless and PUSHES 80% of the accrued fee to the recipient, in both currencies.
contract FakeFactory {
    uint16 public constant CREATOR_SHARE_BPS = 8_000;
    IQuadra.Launch internal _launch;
    mapping(address => mapping(address => uint256)) public owed;
    uint256 public accruedQuote;
    uint256 public accruedCoin;
    bool public pushFails;

    function set(IQuadra.Launch memory l) external { _launch = l; }
    function accrue(uint256 q, uint256 c) external { accruedQuote += q; accruedCoin += c; }
    function setPushFails(bool v) external { pushFails = v; }
    function launches(address) external view returns (IQuadra.Launch memory) { return _launch; }

    function collect(address) external returns (uint256 a0, uint256 a1) {
        a0 = accruedQuote; a1 = accruedCoin;
        accruedQuote = 0; accruedCoin = 0;
        _split(_launch.quote, a0);
        _split(_launch.token, a1);
    }

    function _split(address currency, uint256 amount) private {
        if (amount == 0) return;
        uint256 toCreator = amount * CREATOR_SHARE_BPS / 10_000;
        if (pushFails) owed[_launch.creatorRecipient][currency] += toCreator;
        else Token(currency).transfer(_launch.creatorRecipient, toCreator);
        // the protocol's remainder simply stays here in the double
    }

    function withdraw(address currency) external {
        uint256 a = owed[msg.sender][currency];
        require(a != 0, "nothing");
        owed[msg.sender][currency] = 0;
        Token(currency).transfer(msg.sender, a);
    }
}

// ───────────────────────────────────────────────────────────────── tests

contract SidecarVaultTest is Test {
    Token coin;
    Token stock;
    FakeFactory pad;
    SidecarVault vault;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    uint256 constant SUPPLY = 1e27;      // Quadra's TOTAL_SUPPLY, read off the chain
    uint256 constant SHARE = 1e8;        // one tokenized share, at its eight decimals

    function setUp() public {
        coin = new Token("SIDECAR", 18);
        stock = new Token("NVDAc", 8);
        pad = new FakeFactory();

        coin.mint(address(this), SUPPLY);

        // Deployed with no coin at all, the way it will be on chain: the launch does not exist yet.
        vault = new SidecarVault(IQuadra(address(pad)));
        // the launcher points the share at the vault, once — then anyone may latch it
        pad.set(IQuadra.Launch({
            creator: address(this), creatorRecipient: address(vault), quote: address(stock),
            token: address(coin), fee: 0x800000, tickSpacing: 200, hooks: address(0xAA)
        }));
        vault.bind(address(coin));
    }

    function _accrue(uint256 q, uint256 c) internal {
        stock.mint(address(pad), q);
        coin.mint(address(pad), c);
        pad.accrue(q, c);
    }

    // ── what it is ────────────────────────────────────────────────────────

    function test_reads_the_quote_off_the_launch_record() public view {
        assertEq(address(vault.QUOTE()), address(stock));
        assertEq(address(vault.COIN()), address(coin));
    }

    function test_bind_refuses_a_coin_that_was_never_launched() public {
        SidecarVault fresh = new SidecarVault(IQuadra(address(pad)));
        pad.set(IQuadra.Launch(address(0), address(0), address(0), address(0), 0, 0, address(0)));
        vm.expectRevert(SidecarVault.WrongLaunch.selector);
        fresh.bind(address(coin));
    }

    /// 🔴 The thing that makes `bind` a latch and not a back door: it only accepts a coin whose
    ///    fee share is ALREADY pointed at this vault. A stranger cannot aim it at a coin of their
    ///    choosing without first owning that launch's share and giving it away to this contract.
    function test_bind_refuses_a_coin_not_pointed_at_this_vault() public {
        SidecarVault fresh = new SidecarVault(IQuadra(address(pad)));
        pad.set(IQuadra.Launch(address(this), address(0xBEEF), address(stock), address(coin), 0x800000, 200, address(0xAA)));
        vm.expectRevert(SidecarVault.NotPointedHere.selector);
        vm.prank(bob);
        fresh.bind(address(coin));
    }

    function test_bind_happens_once_and_never_again() public {
        vm.expectRevert(SidecarVault.AlreadyBound.selector);
        vault.bind(address(coin));

        // not even to the same coin, from anyone
        vm.prank(bob);
        vm.expectRevert(SidecarVault.AlreadyBound.selector);
        vault.bind(address(coin));
    }

    function test_nothing_works_before_it_is_bound() public {
        SidecarVault fresh = new SidecarVault(IQuadra(address(pad)));
        assertFalse(fresh.bound());
        assertEq(fresh.backing(), 0, "a view answers 0 rather than reverting");

        vm.expectRevert(SidecarVault.NotBound.selector); fresh.pull();
        vm.expectRevert(SidecarVault.NotBound.selector); fresh.redeem(1e18);
        vm.expectRevert(SidecarVault.NotBound.selector); fresh.circulating();
    }

    /// The latch is permissionless: whoever notices may close it, and the result is the same.
    function test_anyone_may_latch_it() public {
        SidecarVault fresh = new SidecarVault(IQuadra(address(pad)));
        pad.set(IQuadra.Launch(address(this), address(fresh), address(stock), address(coin), 0x800000, 200, address(0xAA)));
        vm.prank(bob);
        fresh.bind(address(coin));
        assertEq(address(fresh.COIN()), address(coin));
        assertEq(address(fresh.QUOTE()), address(stock), "the quote is read, never passed in");
    }

    /// 🔴 The guarantee is an absence, so the test is an absence too: the vault must expose no
    ///    function that could move the fee destination, drain it, or approve anyone.
    function test_no_function_can_move_the_money_except_redeem() public {
        string[10] memory forbidden = [
            "setCreatorRecipient(address,address)",
            "setCoin(address)",
            "setQuote(address)",
            "transfer(address,uint256)",
            "approve(address,uint256)",
            "sweep(address)",
            "rescue(address,uint256)",
            "owner()",
            "upgradeTo(address)",
            "execute(address,bytes)"
        ];
        for (uint256 i = 0; i < forbidden.length; i++) {
            (bool ok,) = address(vault).call(abi.encodeWithSignature(forbidden[i]));
            assertFalse(ok, forbidden[i]);
        }
    }

    // ── pulling ───────────────────────────────────────────────────────────

    function test_pull_records_what_actually_arrived() public {
        _accrue(100 * SHARE, 500e18);
        (uint256 q, uint256 c) = vault.pull();
        assertEq(q, 80 * SHARE, "80% of the stock");
        assertEq(c, 400e18, "80% of the coin");
        assertEq(vault.collectedQuote(), 80 * SHARE);
        assertEq(stock.balanceOf(address(vault)), 80 * SHARE);
    }

    function test_pull_is_permissionless_and_a_no_op_when_nothing_accrued() public {
        vm.prank(bob);
        (uint256 q, uint256 c) = vault.pull();
        assertEq(q, 0); assertEq(c, 0);
    }

    /// The factory keeps a failed push as `owed` rather than reverting everyone's payout. The only
    /// way that balance ever moves is the recipient pulling it, so the vault must pull it.
    /// 🔴 One call, not two. The vault collects and then drains `owed` in the SAME transaction, so
    ///    a push that failed is invisible from outside: the money still lands. Writing this test
    ///    expecting two calls is what surfaced that — the first assertion failed with the stock
    ///    already in the vault.
    function test_pull_drains_what_a_failed_push_left_owed_in_one_call() public {
        pad.setPushFails(true);
        _accrue(100 * SHARE, 0);

        (uint256 q,) = vault.pull();

        assertEq(q, 80 * SHARE, "arrived anyway, by being pulled");
        assertEq(stock.balanceOf(address(vault)), 80 * SHARE);
        assertEq(pad.owed(address(vault), address(stock)), 0, "nothing left behind");
        assertEq(vault.collectedQuote(), 80 * SHARE);
    }

    /// And a push that failed and was never pulled stays claimable: a later `pull` takes it even
    /// though that round accrued nothing of its own.
    function test_an_old_owed_balance_is_still_claimable_later() public {
        pad.setPushFails(true);
        stock.mint(address(pad), 100 * SHARE);
        pad.accrue(100 * SHARE, 0);
        // collect without the vault's own drain, the way an outsider calling the pad would
        pad.collect(address(coin));
        assertEq(pad.owed(address(vault), address(stock)), 80 * SHARE);

        pad.setPushFails(false);
        (uint256 q,) = vault.pull();
        assertEq(q, 80 * SHARE, "pulled out of owed");
    }

    // ── redeeming ─────────────────────────────────────────────────────────

    function test_redeem_burns_and_pays_pro_rata() public {
        _accrue(1000 * SHARE, 0);
        vault.pull();                                  // 800 shares in the vault

        coin.transfer(alice, SUPPLY / 100);            // alice holds 1% of the supply
        vm.startPrank(alice);
        coin.approve(address(vault), type(uint256).max);
        uint256 out = vault.redeem(SUPPLY / 100);
        vm.stopPrank();

        // circulating at that moment is the whole supply (the vault holds no coin), so 1% of 800
        assertEq(out, 8 * SHARE, "1% of the stock held");
        assertEq(stock.balanceOf(alice), 8 * SHARE);
        assertEq(coin.balanceOf(vault.DEAD()), SUPPLY / 100, "burned, not held");
        assertEq(vault.burnedCoin(), SUPPLY / 100);
    }

    function test_redeem_refuses_when_nothing_backs_it() public {
        coin.transfer(alice, 1e18);
        vm.startPrank(alice);
        coin.approve(address(vault), type(uint256).max);
        vm.expectRevert(SidecarVault.NothingBacking.selector);
        vault.redeem(1e18);
        vm.stopPrank();
    }

    function test_redeem_refuses_zero() public {
        vm.expectRevert(SidecarVault.ZeroAmount.selector);
        vault.redeem(0);
    }

    function test_redeem_cannot_spend_coins_it_was_not_given() public {
        _accrue(1000 * SHARE, 0);
        vault.pull();
        coin.transfer(alice, 1e18);
        vm.prank(alice);                                // no approval
        vm.expectRevert(SidecarVault.TransferFailed.selector);
        vault.redeem(1e18);
    }

    /// 🔴 The coin the vault itself was paid is NOT backing itself. It must leave the denominator,
    ///    or the vault silently dilutes every holder in its own favour.
    function test_coin_paid_to_the_vault_leaves_the_denominator() public {
        _accrue(1000 * SHARE, SUPPLY / 10);            // the vault is paid coin as well as stock
        vault.pull();
        uint256 vaultCoin = coin.balanceOf(address(vault));
        assertGt(vaultCoin, 0);
        assertEq(vault.circulating(), coin.totalSupply() - vaultCoin);
    }

    /// Flooring must never pay out more than the burn is worth, and the dust it leaves must lift
    /// the remaining holders rather than vanish.
    function test_backing_never_falls_when_somebody_redeems() public {
        _accrue(1000 * SHARE, 0);
        vault.pull();
        coin.transfer(alice, SUPPLY / 3);

        uint256 before = vault.backing();
        vm.startPrank(alice);
        coin.approve(address(vault), type(uint256).max);
        vault.redeem(SUPPLY / 3);
        vm.stopPrank();
        assertGe(vault.backing(), before, "a redemption may only lift the backing");
    }

    function testFuzz_redeem_never_pays_more_than_the_share(uint96 accrued, uint96 amount) public {
        vm.assume(accrued > 0 && amount > 0);
        _accrue(accrued, 0);
        vault.pull();
        uint256 held = stock.balanceOf(address(vault));
        vm.assume(held > 0);
        uint256 amt = bound(uint256(amount), 1, SUPPLY / 2);

        uint256 supply = vault.circulating();
        uint256 expected = (held * amt) / supply;
        vm.assume(expected > 0);

        coin.transfer(alice, amt);
        vm.startPrank(alice);
        coin.approve(address(vault), type(uint256).max);
        uint256 out = vault.redeem(amt);
        vm.stopPrank();

        assertEq(out, expected);
        assertLe(out, held, "never more than it holds");
    }
}

// ───────────────────────────────────────────────────── the standing invariant

contract VaultHandler is Test {
    SidecarVault public vault;
    Token public coin;
    Token public stock;
    FakeFactory public pad;
    address[3] public actors = [address(0x1), address(0x2), address(0x3)];

    constructor(SidecarVault v, Token c, Token s, FakeFactory p) {
        vault = v; coin = c; stock = s; pad = p;
    }

    function accrueAndPull(uint96 q, uint96 c) external {
        stock.mint(address(pad), q); coin.mint(address(pad), c);
        pad.accrue(q, c);
        vault.pull();
    }

    function redeem(uint256 actorSeed, uint96 amount) external {
        address a = actors[actorSeed % actors.length];
        uint256 amt = bound(uint256(amount), 1, 1e24);
        if (coin.balanceOf(a) < amt) return;
        vm.startPrank(a);
        coin.approve(address(vault), type(uint256).max);
        try vault.redeem(amt) {} catch {}
        vm.stopPrank();
    }

    function hand(uint256 actorSeed, uint96 amount) external {
        address a = actors[actorSeed % actors.length];
        uint256 amt = bound(uint256(amount), 0, coin.balanceOf(address(this)));
        if (amt == 0) return;
        coin.transfer(a, amt);
    }
}

contract SidecarVaultInvariant is Test {
    Token coin; Token stock; FakeFactory pad; SidecarVault vault; VaultHandler handler;

    function setUp() public {
        coin = new Token("SIDECAR", 18);
        stock = new Token("NVDAc", 8);
        pad = new FakeFactory();
        coin.mint(address(this), 1e27);
        vault = new SidecarVault(IQuadra(address(pad)));
        pad.set(IQuadra.Launch(address(this), address(vault), address(stock), address(coin), 0x800000, 200, address(0xAA)));
        vault.bind(address(coin));

        handler = new VaultHandler(vault, coin, stock, pad);
        coin.transfer(address(handler), 1e27);
        targetContract(address(handler));
    }

    /// Everything that ever came in either still sits here or left through a burn. There is no
    /// third place for it to be, because there is no third function.
    function invariant_nothing_leaves_except_through_a_burn() public view {
        assertEq(
            stock.balanceOf(address(vault)) + vault.redeemedQuote(),
            vault.collectedQuote(),
            "stock held + stock redeemed == stock collected"
        );
    }

    function invariant_burned_coin_matches_the_graveyard() public view {
        assertEq(coin.balanceOf(vault.DEAD()), vault.burnedCoin());
    }

    function invariant_the_vault_never_holds_a_negative_claim() public view {
        assertLe(vault.redeemedQuote(), vault.collectedQuote());
    }
}

/// A coin that calls back into the vault the moment it is asked to move. Not a realistic SIDECAR —
/// Quadra mints a plain ERC-20 — but the vault is immutable, so the branch is closed and tested.
contract HostileCoin {
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    SidecarVault public vault;
    bool public striking;

    function mint(address to, uint256 a) external { balanceOf[to] += a; totalSupply += a; }
    function aim(SidecarVault v) external { vault = v; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) { return _move(msg.sender, to, a); }

    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        if (address(vault) != address(0) && !striking) {
            striking = true;
            try vault.redeem(a) {} catch { }   // the second bite
            striking = false;
        }
        return _move(f, t, a);
    }
    function _move(address f, address t, uint256 a) private returns (bool) {
        require(balanceOf[f] >= a, "balance"); balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}

contract ReentrancyTest is Test {
    HostileCoin coin; Token stock; FakeFactory pad; SidecarVault vault;
    address alice = address(0xA11CE);

    function setUp() public {
        coin = new HostileCoin();
        stock = new Token("NVDAc", 8);
        pad = new FakeFactory();
        coin.mint(address(this), 1e27);
        vault = new SidecarVault(IQuadra(address(pad)));
        pad.set(IQuadra.Launch(address(this), address(vault), address(stock), address(coin), 0x800000, 200, address(0xAA)));
        vault.bind(address(coin));
        coin.aim(vault);

        stock.mint(address(pad), 1000 * 1e8);
        pad.accrue(1000 * 1e8, 0);
        vault.pull();
    }

    /// 🔴 Without the guard the inner call reads a balance the outer call has not yet spent, and
    ///    the vault pays the same stock twice for one burn.
    function test_a_coin_that_calls_back_cannot_claim_twice() public {
        coin.mint(alice, 1e26);
        uint256 held = stock.balanceOf(address(vault));

        vm.startPrank(alice);
        coin.approve(address(vault), type(uint256).max);
        uint256 out = vault.redeem(1e26);
        vm.stopPrank();

        assertEq(stock.balanceOf(alice), out, "paid exactly once");
        assertEq(stock.balanceOf(address(vault)), held - out, "and the vault lost exactly that");
        assertEq(vault.redeemedQuote(), out);
    }
}
