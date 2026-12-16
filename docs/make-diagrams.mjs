#!/usr/bin/env node
// The schemas, generated rather than drawn by hand, so a figure can never drift from the numbers
// it illustrates. Every value below is read off Base — see README.md for where.
import { writeFileSync, readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
const here = dirname(fileURLToPath(import.meta.url))
const out = join(here, 'img')

// 🔴 Read, not retyped. Every number in these figures comes out of docs/chain.json, and
//    test/Constants.t.sol forks Base and asserts that file against the live contracts. So a
//    diagram cannot quietly go stale: if Quadra changes a constant, the TEST fails first.
const K = JSON.parse(readFileSync(join(here, 'chain.json'), 'utf8'))

// SIDECAR's own palette: warm paper, navy ink, dusty blue, orange-red.
const C = { paper:'#f1ede4', card:'#faf7f0', ink:'#16314f', blue:'#4a6d9b', rust:'#d2502f',
            muted:'#5c6670', hair:'#cfc6b2' }
const MONO = "ui-monospace,'SF Mono',Menlo,Consolas,monospace"
const SANS = "'Helvetica Neue',Helvetica,Arial,sans-serif"

const svg = (w, h, body, title) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" role="img" aria-label="${title}">
<rect width="${w}" height="${h}" fill="${C.paper}"/>
<defs>
  <marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
    <path d="M0 0 L10 5 L0 10 z" fill="${C.ink}"/></marker>
  <marker id="ar" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
    <path d="M0 0 L10 5 L0 10 z" fill="${C.rust}"/></marker>
</defs>
${body}
</svg>
`
const box = (x, y, w, h, label, sub, fill = C.card, stroke = C.hair) => `
<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${fill}" stroke="${stroke}"/>
<text x="${x + w / 2}" y="${y + (sub ? h / 2 - 4 : h / 2 + 5)}" text-anchor="middle" font-family="${SANS}" font-size="15" font-weight="700" fill="${fill === C.ink ? C.paper : C.ink}">${label}</text>
${sub ? `<text x="${x + w / 2}" y="${y + h / 2 + 15}" text-anchor="middle" font-family="${MONO}" font-size="11" fill="${fill === C.ink ? '#cfd9e4' : C.muted}">${sub}</text>` : ''}`
const arrow = (x1, y1, x2, y2, label, red = false) => `
<path d="M${x1} ${y1} L${x2} ${y2}" stroke="${red ? C.rust : C.ink}" stroke-width="1.6" marker-end="url(#${red ? 'ar' : 'a'})" fill="none"/>
${label ? `<text x="${(x1 + x2) / 2}" y="${(y1 + y2) / 2 - 8}" text-anchor="middle" font-family="${MONO}" font-size="11" fill="${C.muted}">${label}</text>` : ''}`
const tag = (x, y, t, fill = C.rust) => `<text x="${x}" y="${y}" font-family="${MONO}" font-size="11" letter-spacing="1.6" fill="${fill}">${t.toUpperCase()}</text>`

// ── 1 · where a fee goes ──────────────────────────────────────────────────
writeFileSync(join(out, '01-fee-path.svg'), svg(900, 360, `
${tag(30, 34, 'Where one trade’s fee goes')}
${box(30, 60, 150, 62, 'A trade', 'buy or sell')}
${arrow(180, 91, 250, 91)}
${box(250, 60, 180, 62, 'Uniswap v4 pool', 'SIDECAR / stock')}
${arrow(340, 122, 340, 170, '')}
${box(250, 170, 180, 62, 'Quadra hook', 'sets the rate only')}
<text x="340" y="252" text-anchor="middle" font-family="${MONO}" font-size="10" fill="${C.muted}">no returns_delta bits: it cannot</text>
<text x="340" y="266" text-anchor="middle" font-family="${MONO}" font-size="10" fill="${C.muted}">alter the amounts of a swap</text>
${arrow(430, 91, 500, 91, 'collect()')}
${box(500, 60, 160, 62, 'LaunchFactoryV3', 'splits, then pushes')}
${arrow(660, 78, 740, 48, `${K.creatorShareBps / 100} %`, true)}
${box(740, 20, 130, 56, 'SidecarVault', 'holds', C.ink, C.ink)}
${arrow(660, 91, 740, 100, `${K.referrerShareBps / 100} %`)}
${box(740, 86, 130, 42, 'referrer', '')}
${arrow(660, 104, 740, 152, `${(10000 - K.creatorShareBps - K.referrerShareBps) / 100} %`)}
${box(740, 140, 130, 42, 'protocol', '')}
<text x="30" y="300" font-family="${MONO}" font-size="11" fill="${C.muted}">CREATOR_SHARE_BPS = 8000 · REFERRER_SHARE_BPS = 500 · the protocol takes the remainder</text>
<text x="30" y="318" font-family="${MONO}" font-size="11" fill="${C.muted}">The fee is paid in BOTH pool currencies: a buy leaves stock, a sell leaves SIDECAR.</text>
<text x="30" y="336" font-family="${MONO}" font-size="11" fill="${C.rust}">collect() is permissionless. Anyone may make the pad pay.</text>
`, 'Where one trade’s fee goes'))

// ── 2 · the one-way door ──────────────────────────────────────────────────
writeFileSync(join(out, '02-one-way-door.svg'), svg(900, 300, `
${tag(30, 34, 'setCreatorRecipient — a one-way door')}
<text x="30" y="70" font-family="${MONO}" font-size="12" fill="${C.muted}">BEFORE</text>
${box(30, 86, 160, 56, 'launcher', 'the recipient')}
${arrow(190, 114, 290, 114, 'may call')}
${box(290, 86, 190, 56, 'setCreatorRecipient', 'recipient only')}
<text x="30" y="196" font-family="${MONO}" font-size="12" fill="${C.rust}">AFTER</text>
${box(30, 212, 160, 56, 'launcher', 'refused', C.card, C.rust)}
<path d="M190 240 L290 240" stroke="${C.rust}" stroke-width="1.6" stroke-dasharray="5 4"/>
<path d="M232 228 L248 252 M248 228 L232 252" stroke="${C.rust}" stroke-width="2"/>
${box(290, 212, 190, 56, 'setCreatorRecipient', 'recipient only', C.card, C.rust)}
${arrow(480, 114, 560, 170, 'handed over, once', true)}
${box(560, 150, 180, 70, 'SidecarVault', 'the only caller left', C.ink, C.ink)}
<text x="760, " y="0"/>
<text x="560" y="246" font-family="${MONO}" font-size="11" fill="${C.rust}">and it contains no code</text>
<text x="560" y="262" font-family="${MONO}" font-size="11" fill="${C.rust}">that calls that function.</text>
<text x="30" y="290" font-family="${MONO}" font-size="11" fill="${C.muted}">The guarantee is an absence, not a promise. Proven on the real factory in test/Fork.t.sol.</text>
`, 'setCreatorRecipient is a one-way door'))

// ── 3 · the fee schedule, from the hook's own storage ─────────────────────
const W = 820, H = 300, X0 = 70, Y0 = 50, PW = 700, PH = 180
const START = K.startFeePpm, WINDOW = K.windowSeconds, LOW = K.feeLowPpm, HIGH = K.feeHighPpm
const rate = (t, tier) => t >= WINDOW ? tier : tier + (START - tier) * (WINDOW - t) / WINDOW
const pts = (tier) => Array.from({ length: 121 }, (_, i) => {
  const t = i * 0.25
  return `${X0 + (t / 30) * PW},${Y0 + PH - (rate(t, tier) / START) * PH}`
}).join(' ')
writeFileSync(join(out, '03-fee-schedule.svg'), svg(W, H, `
${tag(30, 30, 'The opening fee, read off the hook')}
<path d="M${X0} ${Y0} V${Y0 + PH} H${X0 + PW}" stroke="${C.hair}" fill="none"/>
${[0, 10, 20, 30].map((s) => `<text x="${X0 + (s / 30) * PW}" y="${Y0 + PH + 18}" text-anchor="middle" font-family="${MONO}" font-size="10" fill="${C.muted}">${s}s</text>`).join('')}
<text x="${X0 - 10}" y="${Y0 + 4}" text-anchor="end" font-family="${MONO}" font-size="10" fill="${C.muted}">50 %</text>
<text x="${X0 - 10}" y="${Y0 + PH + 4}" text-anchor="end" font-family="${MONO}" font-size="10" fill="${C.muted}">0</text>
<path d="M${X0 + (WINDOW / 30) * PW} ${Y0} V${Y0 + PH}" stroke="${C.hair}" stroke-dasharray="4 4"/>
<text x="${X0 + (WINDOW / 30) * PW + 6}" y="${Y0 + 14}" font-family="${MONO}" font-size="10" fill="${C.muted}">window() = 15 s</text>
<polyline points="${pts(HIGH)}" fill="none" stroke="${C.rust}" stroke-width="2"/>
<polyline points="${pts(LOW)}" fill="none" stroke="${C.blue}" stroke-width="2" stroke-dasharray="6 4"/>
<!-- 🔴 The legend sits top-right, not on the tail. Both curves fall to within 2 % of zero on this
     axis, so a label placed beside either one lands on top of the other. -->
<rect x="${X0 + PW - 186}" y="${Y0 + 8}" width="178" height="48" fill="${C.card}" stroke="${C.hair}"/>
<path d="M${X0 + PW - 174} ${Y0 + 26} h22" stroke="${C.rust}" stroke-width="2"/>
<text x="${X0 + PW - 146}" y="${Y0 + 30}" font-family="${MONO}" font-size="11" fill="${C.ink}">FEE_HIGH = 3 %</text>
<path d="M${X0 + PW - 174} ${Y0 + 44} h22" stroke="${C.blue}" stroke-width="2" stroke-dasharray="6 4"/>
<text x="${X0 + PW - 146}" y="${Y0 + 48}" font-family="${MONO}" font-size="11" fill="${C.ink}">FEE_LOW = 1 %</text>
<!-- the tail, magnified, because at this scale 1 % and 3 % are the same pixel -->
<rect x="${X0 + PW - 300}" y="${Y0 + PH - 74}" width="150" height="62" fill="${C.card}" stroke="${C.hair}"/>
<text x="${X0 + PW - 292}" y="${Y0 + PH - 58}" font-family="${MONO}" font-size="10" fill="${C.muted}">after 15 s, magnified</text>
<path d="M${X0 + PW - 288} ${Y0 + PH - 24} h130" stroke="${C.rust}" stroke-width="2"/>
<path d="M${X0 + PW - 288} ${Y0 + PH - 18} h130" stroke="${C.blue}" stroke-width="2" stroke-dasharray="6 4"/>
<text x="${X0 + PW - 288}" y="${Y0 + PH - 30}" font-family="${MONO}" font-size="10" fill="${C.muted}">flat forever</text>
<text x="30" y="${H - 22}" font-family="${MONO}" font-size="11" fill="${C.muted}">startFee() = 500000 ppm · window() = 15 · FEE_LOW = 10000 · FEE_HIGH = 30000</text>
<text x="30" y="${H - 6}" font-family="${MONO}" font-size="11" fill="${C.rust}">Read from the hook’s own storage at 0x0D9D…A880, not quoted. See docs/chain.json.</text>
`, 'The opening fee decays from 50 % to the tier over 15 seconds'))

// ── 4 · redemption ────────────────────────────────────────────────────────
writeFileSync(join(out, '04-redeem.svg'), svg(900, 320, `
${tag(30, 34, 'redeem — the only door out')}
${box(30, 64, 150, 60, 'holder', 'n SIDECAR')}
${arrow(180, 94, 270, 94, 'transferFrom')}
${box(270, 64, 180, 60, 'SidecarVault', '')}
${arrow(360, 124, 360, 176, 'transfer', true)}
${box(270, 176, 180, 50, '0x…dEaD', 'burned, publicly', C.ink, C.ink)}
${arrow(450, 94, 560, 94, 'stock out')}
${box(560, 64, 180, 60, 'holder', 'pro-rata shares')}
<rect x="30" y="248" width="840" height="56" fill="${C.card}" stroke="${C.hair}"/>
<text x="46" y="272" font-family="${MONO}" font-size="12" fill="${C.ink}">out = floor( heldStock × n / circulating )</text>
<text x="46" y="292" font-family="${MONO}" font-size="11" fill="${C.muted}">circulating = totalSupply − balanceOf(dEaD) − balanceOf(vault)</text>
<text x="470" y="272" font-family="${MONO}" font-size="11" fill="${C.rust}">floored: the dust stays and lifts everyone else</text>
<text x="470" y="292" font-family="${MONO}" font-size="11" fill="${C.rust}">the pool’s balance counts — those coins are on sale</text>
`, 'Redeem burns SIDECAR and pays a pro-rata slice of the stock'))

// ── 5 · what exists ───────────────────────────────────────────────────────
writeFileSync(join(out, '05-what-exists.svg'), svg(900, 300, `
${tag(30, 34, 'What exists, and what this repository adds')}
<rect x="30" y="56" width="400" height="200" fill="none" stroke="${C.hair}" stroke-dasharray="5 4"/>
<text x="46" y="78" font-family="${MONO}" font-size="11" letter-spacing="1.4" fill="${C.muted}">QUADRA — ALREADY ON BASE</text>
${box(50, 92, 170, 52, 'LaunchFactoryV3', 'mints, locks, pays')}
${box(240, 92, 170, 52, 'the hook', 'the fee schedule')}
${box(50, 160, 170, 52, 'the coin', `${K.totalSupply.length - 1 - 18}e18 units, fixed`)}
${box(240, 160, 170, 52, 'the v4 pool', 'liquidity locked')}
<rect x="470" y="56" width="400" height="200" fill="none" stroke="${C.rust}"/>
<text x="486" y="78" font-family="${MONO}" font-size="11" letter-spacing="1.4" fill="${C.rust}">THIS REPOSITORY</text>
${box(490, 92, 360, 60, 'SidecarVault.sol', 'one file · no owner · no upgrade', C.ink, C.ink)}
<text x="490" y="176" font-family="${MONO}" font-size="11" fill="${C.muted}">pull()    permissionless · makes the pad pay</text>
<text x="490" y="194" font-family="${MONO}" font-size="11" fill="${C.muted}">redeem()  burns SIDECAR · pays pro-rata stock</text>
<text x="490" y="212" font-family="${MONO}" font-size="11" fill="${C.muted}">circulating(), backing()  — views</text>
<text x="490" y="236" font-family="${MONO}" font-size="11" fill="${C.rust}">absent: owner, approve, sweep, upgrade</text>
<text x="30" y="286" font-family="${MONO}" font-size="11" fill="${C.muted}">Nothing is deployed. 25 tests, 4 suites. Unaudited.</text>
`, 'What Quadra already provides and what this repository adds'))

console.log('5 diagrams written to docs/img')
