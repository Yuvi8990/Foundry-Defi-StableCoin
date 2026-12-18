<div align="center">
  <!-- Unified Live-Synced SVG Showcase (links straight to the interactive Chainlink slider & vault simulator on GitHub Pages) -->
  <a href="https://yuvi8990.github.io/Foundry-Defi-StableCoin/" target="_blank">
    <img src="./img/dsc_showcase.svg" alt="Decentralized StableCoin (DSC) — 200% Overcollateralized Engine & Live Simulator (Click to launch interactive controls)" width="100%" />
  </a>
  <br />
  <sub><b>Interactive Simulator:</b> <a href="https://yuvi8990.github.io/Foundry-Defi-StableCoin/">Drag the Chainlink WETH/USD price bar, tilt the 2:1 balance scale &amp; test MEV liquidations live &rarr;</a></sub>
</div>

<br />

# 🏛️ Foundry DeFi StableCoin (`DSC`)

![Solidity](https://img.shields.io/badge/Solidity-0.8.34-363636?style=for-the-badge&logo=solidity)
![Foundry](https://img.shields.io/badge/Foundry-Forge%20%7C%20Anvil%20%7C%20Cast-FFDB1C?style=for-the-badge)
![OpenZeppelin](https://img.shields.io/badge/OpenZeppelin-v5-4E5EE4?style=for-the-badge&logo=openzeppelin)
![Chainlink](https://img.shields.io/badge/Chainlink-Price%20Feeds-375BD2?style=for-the-badge&logo=chainlink)
![Collateralization](https://img.shields.io/badge/Min%20Collateral-200%25-10B981?style=for-the-badge)
![License](https://img.shields.io/badge/License-MIT-green?style=for-the-badge)

**Author & Technical Notes:** Yuvraj Singh  
**Course Reference:** All smart contracts, tests, and technical notes are written by me, built with guidance from Patrick Collins' **Cyfrin Updraft — Advanced Foundry (DeFi StableCoin)** curriculum.

> **Why This Matters (In Plain English):** Stablecoins usually stay pegged to `$1` either because a company promises bank reserves exist (*fiat-backed*) or because complex monetary policy tries to defend the peg. This project implements a purely transparent, rule-based vault on Ethereum: to print **`$1`** of **`DSC`**, you must lock at least **`$2`** of volatile crypto (`WETH`/`WBTC`). If market prices crash toward that threshold, anyone can step in, pay down the debt, and claim discounted collateral — defending the `$1` peg mathematically without a central bank.

<details>
<summary><strong>🛠️ What I Built &amp; Investigated Beyond the Course (Interactive Lab + Deep Audits)</strong></summary>

<br />

* **Interactive Solvency &amp; Liquidation Lab ([Launch Live Simulator](https://yuvi8990.github.io/Foundry-Defi-StableCoin/)):** Designed a zero-dependency HTML/SVG/JS simulator (`docs/index.html`) + synchronized SVG showcase (`img/dsc_showcase.svg`) wired directly to `DSCEngine.sol`'s Health Factor and `2:1` balance-scale physics so anyone can stress-test market crashes visually.
* **Custom Edge-Case Engineering (`DSCEngineTest.t.sol`):** Authored `29` isolated Foundry unit tests including failure injection via `vm.mockCall`, forced `ERC20` mint failures (`MockFailedMintDSC`), and the **`105%` partial-liquidation Health Factor trap** (`DSCEngine__HealthFactorNotImproved`).
* **EVM &amp; Fixed-Point Reasoning:** Diagnosed and documented why `_calculateHealthFactor` requires a zero-debt `type(uint256).max` guard, why `depositCollateralAndMintDsc` omits `nonReentrant`, and how `multiply-before-divide` precision scaling avoids silent truncation.

</details>

---

## Table of Contents

1. [What This Protocol Does (3 Design Pillars)](#1-what-this-protocol-does-3-design-pillars)
2. [Core Protocol Numbers & Network Config](#2-core-protocol-numbers--network-config)
3. [System Architecture & Flow Diagrams](#3-system-architecture--flow-diagrams)
4. [Interactive Math Walkthroughs (Click to Expand)](#4-interactive-math-walkthroughs-click-to-expand)
5. [Deep Dive: EVM Internals, Math & Security](#5-deep-dive-evm-internals-math--security)
6. [Honest Audit: Known Protocol Limitations](#6-honest-audit-known-protocol-limitations)
7. [Tests & Gas Report (`29` Unit Tests + Fuzzing Roadmap)](#7-tests--gas-report-29-unit-tests--fuzzing-roadmap)
8. [Repository Layout & Quickstart Commands](#8-repository-layout--quickstart-commands)

---

## 1. What This Protocol Does (3 Design Pillars)

`DecentralizedStableCoin` (`DSC`) is a minimalist, MakerDAO-style decentralized stablecoin system built in Solidity `0.8.34` with Foundry. It runs on three rules:

1. **Relative Stability (Pegged to `$1.00` USD):** Chainlink Price Feeds convert deposited crypto collateral into live USD values so `1 DSC ≈ $1.00`.
2. **Algorithmic & Decentralized:** There is no company, bank account, or admin freezing wallets. Smart contract math controls minting, burning, and open third-party liquidations.
3. **Exogenous Crypto Collateral (`WETH` & `WBTC`):** `DSC` is backed only by outside crypto assets that exist independently of `DSC`. This avoids the endogenous death-spiral problem (like Terra/LUNA, where the backing asset and the stablecoin collapse together).

> **Core Rule:** The total USD value of collateral locked in `DSCEngine` must always stay above the total supply of `DSC` (`200%` minimum collateralization per position).

---

## 2. Core Protocol Numbers & Network Config

### `DSCEngine.sol` Constants

| Constant | Value | What It Does |
| :--- | :--- | :--- |
| `ADDITIONAL_FEED_PRECISION` | `1e10` | Scales 8-decimal Chainlink prices (`1e8`) up to 18-decimal wei (`1e18`) |
| `PRECISION` | `1e18` | Standard 18-decimal fixed-point base |
| `LIQUIDATION_THRESHOLD` | `50` | Only `50%` of collateral USD value counts toward borrowing power (**`200%` min collateral**) |
| `LIQUIDATION_PRECISION` | `100` | Denominator for percentage math (`50 / 100 = 50%`) |
| `MIN_HEALTH_FACTOR` | `1e18` | Minimum safe Health Factor (`1.0`); anything below `1e18` can be liquidated |
| `LIQUIDATION_BONUS` | `10` | **`10%`** bonus collateral paid to liquidators (`10 / 100`) |

### `OracleLib.sol` *(Planned)*

| Constant | Value | What It Does |
| :--- | :--- | :--- |
| `TIMEOUT` | `3 hours` (`10,800s`) | Maximum age (`block.timestamp - updatedAt`) before reverting with `OracleLib__StalePrice()` |

<details>
<summary><strong>🌐 Network Addresses & Local Mock Defaults (<code>HelperConfig.s.sol</code>)</strong></summary>

<br />

**Sepolia Testnet (`chainId: 11155111`)**
* `WETH/USD` Price Feed: `0x694AA1769357215DE4FAC081bf1f309aDC325306`
* `WBTC/USD` Price Feed: `0x1b44F3514812d835EB1BDB0acB33d3fA3351Ee43`
* `WETH` Token: `0xdd13E55209Fd76AfE204dBda4007C227904f0a81`
* `WBTC` Token: `0x8f3Cf7ad23Cd3CaDbD9735AFf958023239c6A063`

**Local Anvil (`chainId: 31337`)**
* `DECIMALS = 8`
* `ETH_USD_PRICE = 2000e8` (`$2,000`)
* `BTC_USD_PRICE = 2000e8` (`$2,000`)
* Automatically deploys local `MockV3Aggregator` feeds and `ERC20Mock` tokens for `WETH` and `WBTC`.

</details>

---

## 3. System Architecture & Flow Diagrams

### Bank Vault vs. Printing Press (ASCII Overview)

```text
  +--------------------+          +------------------------------------------+          +---------------------------------+
  |  Users & Bots      |          |   DSCEngine.sol  ("The Bank Vault")      |          |  DecentralizedStableCoin.sol    |
  |                    |          |                                          |          |  ("The Printing Press")         |
  |  • Deposit WETH/BTC| -------> |  • Holds WETH & WBTC via IERC20          | --only-> |  • ERC20._balances (user DSC)   |
  |  • Mint / Burn DSC |          |  • Tracks s_collateralDeposited          |  Owner   |  • ERC20._totalSupply           |
  |  • Redeem / Liquid.| <------- |  • Tracks s_DSCMinted (user debt)        | -------> |  • mint() & burn() locked to    |
  +--------------------+          |  • Checks Health Factor >= 1e18          |          |    DSCEngine via Ownable        |
                                  +--------------------+---------------------+          +---------------------------------+
                                                       |
                                                       | reads live USD price (1e8 * 1e10)
                                                       v
                                  +------------------------------------------+
                                  |  Chainlink AggregatorV3Interface         |
                                  |  (+ Planned OracleLib 3h staleness check)|
                                  +------------------------------------------+
```

### End-to-End Protocol Flow (Mermaid)

```mermaid
flowchart TD
    subgraph User_Actions ["User Actions"]
        U1["Deposit WETH / WBTC"] --> E1["depositCollateral()"]
        U2["Borrow Stablecoin"] --> E2["mintDSC()"]
        U3["Repay Debt"] --> E3["burnDSC()"]
        U4["Withdraw Collateral"] --> E4["redeemCollateral()"]
    end

    subgraph Engine ["DSCEngine.sol (Core Vault)"]
        E1 --> S1["Update s_collateralDeposited & pull ERC20 via transferFrom"]
        E2 --> S2["Add to s_DSCMinted & check _revertIfHealthFactorIsBroken"]
        S2 --> M1["Call i_dsc.mint(msg.sender, amount)"]
        E3 --> S3["Reduce s_DSCMinted, pull DSC & call i_dsc.burn()"]
        E4 --> S4["Reduce s_collateralDeposited, send ERC20 & check Health Factor"]
    end

    subgraph Oracle ["Price Oracle"]
        O1["Chainlink Price Feeds (WETH/USD, WBTC/USD)"] -.->|"USD Valuation"| S2
        O1 -.->|"USD Valuation"| S4
    end

    subgraph Token ["DecentralizedStableCoin.sol"]
        M1 --> T1["Mint DSC to User"]
        S3 --> T2["Burn DSC from Supply"]
    end
```

### Liquidation & Health Factor Flow (Mermaid)

```mermaid
flowchart TD
    L1["Liquidator calls liquidate(collateral, user, debtToCover)"] --> L2{"Is user's starting HF < 1e18?"}
    L2 -- "No (HF >= 1e18)" --> R1["Revert: DSCEngine__HealthFactorOk()"]
    L2 -- "Yes (Undercollateralized)" --> L3["Convert debtToCover USD into collateral tokens via Chainlink"]
    L3 --> L4["Add 10% Liquidation Bonus: totalCollateral = base + (base * 10 / 100)"]
    L4 --> L5["Seize collateral + 10% bonus to liquidator (_redeemCollateral)"]
    L5 --> L6["Burn liquidator's DSC on behalf of user (_burnDsc)"]
    L6 --> L7{"Is endingUserHF > startingUserHF?"}
    L7 -- "No" --> R2["Revert: DSCEngine__HealthFactorNotImproved()"]
    L7 -- "Yes" --> L8["Check _revertIfHealthFactorIsBroken(msg.sender)"]
    L8 --> L9["Liquidation Complete — Debt Covered & Collateral Seized"]
```

---

## 4. Interactive Math Walkthroughs (Click to Expand)

The Health Factor formula inside `_calculateHealthFactor` is:

$$\text{Collateral Adjusted for Threshold} = \frac{\text{Collateral Value (USD)} \times 50}{100}$$

$$\text{Health Factor} = \frac{\text{Collateral Adjusted for Threshold} \times 10^{18}}{\text{Total DSC Minted}}$$

Click any scenario below to trace the exact numbers through `DSCEngine.sol`:

<details>
<summary><strong>🟢 Scenario 1: Healthy Position — Minting at the 200% Boundary</strong></summary>

<br />

* **Setup:** User deposits `1 WETH` when `ETH = $2,000`.
* **Collateral USD Value:** `$2,000` (`2000e18`).
* **Adjusted Collateral (`50%` threshold):** `$2,000 × 50 / 100 = $1,000`.
* **User Mints:** `1,000 DSC` (`1000e18`).
* **Health Factor:** `($1,000 × 1e18) / $1,000 = 1e18` (**`1.0`** — exact minimum safe threshold).
* **Result:** Transaction succeeds. Trying to mint even `1 wei` more drops `HF < 1e18` and reverts with `DSCEngine__BreaksHealthFactor`.

</details>

<details>
<summary><strong>🟡 Scenario 2: Market Drop & Profitable Liquidation (+10% Bonus)</strong></summary>

<br />

* **Setup:** Same user holds `1 WETH` and `1,000 DSC` debt. `ETH` drops from `$2,000` to **`$1,800`**.
* **New Adjusted Collateral:** `$1,800 × 50 / 100 = $900`.
* **New Health Factor:** `$900 / $1,000 = 0.90` (`0.9e18 < 1e18`) — **liquidatable**.
* **Liquidator Action:** Pays `1,000 DSC` (`$1,000` debt) to `liquidate()`.
* **Base Collateral Seized:** `$1,000 / $1,800 = 0.5555... WETH`.
* **10% Liquidator Bonus:** `+0.0555... WETH` (`$100` extra).
* **Total Paid to Liquidator:** `0.6111... WETH` (**`$1,100`** worth of ETH for `$1,000` of DSC = **`$100` profit**).
* **Remaining Position:** User's debt is now `0 DSC` (`HF = type(uint256).max`), and the user still keeps `~0.3888 WETH` (`$700`).

</details>

<details>
<summary><strong>🔴 Scenario 3: The 105% Partial-Liquidation Trap (Tested in <code>DSCEngineTest</code>)</strong></summary>

<br />

* **Why `HealthFactorNotImproved` exists:** Suppose a user has `1 WETH` and `1,000 DSC` debt, and `ETH` crashes hard to **`$1,050`** (`105%` collateralization, `HF = 0.525`).
* Suppose a liquidator tries to cover only **`$500` DSC** (a partial liquidation).
* Because the liquidator takes `$500` + `10%` bonus = **`$550`** worth of ETH, the user is left with `$1,050 - $550 = $500` of ETH backing `$500` of remaining debt (`100%` collateralization).
* **Ending Health Factor:** `($500 × 50 / 100) / $500 = 0.50` — **worse than the starting `0.525`!**
* **Result:** `DSCEngine` catches `endingUserHealthFactor <= startingUserHealthFactor` and reverts with `DSCEngine__HealthFactorNotImproved()` (same `105%` crash / `50%` partial-cover ratio tested at `10×` scale in `testMustImproveHealthFactorOnLiquidation`).

</details>

---

## 5. Deep Dive: EVM Internals, Math & Security

### 1. Separation of Concerns & `Ownable` Custody
`DSCEngine` holds the collateral (`WETH`/`WBTC`) and tracks user debt (`s_DSCMinted`), while `DecentralizedStableCoin` (`i_dsc`) only handles the ERC-20 token ledger (`_balances`, `_totalSupply`).
* `DeployDSC.s.sol` deploys both contracts and immediately calls `dsc.transferOwnership(address(engine))`.
* `DecentralizedStableCoin` explicitly overrides `ERC20Burnable.burn()` with `onlyOwner`. Without that override, the inherited `public burn()` would stay open, letting users destroy their DSC directly without `DSCEngine` reducing their `s_DSCMinted` debt balance.

### 2. EVM Atomicity, Undo Journaling & Defense-in-Depth
Every state write happens inside a single indivisible EVM transaction tracked by an undo journal. If `_revertIfHealthFactorIsBroken` or `if (!success) revert` triggers at the end of a function, every earlier storage update in that transaction rolls back completely.
* **CEI + `ReentrancyGuard`:** Functions follow **Checks → Effects → Interactions** and pair it with OpenZeppelin's `ReentrancyGuard`. OpenZeppelin uses `uint256` states (`1` and `2`) instead of a `bool` or `0`/`1` toggle, avoiding extra bit-masking and avoiding the expensive `20,000` gas cost of writing `0 -> non-zero` on every call.
* **Combo Wrapper Design:** `depositCollateralAndMintDsc` and `redeemCollateralByBurningDsc` intentionally omit `nonReentrant` and call the `public` sub-functions internally (without `this.`). That avoids a self-reentrancy deadlock and keeps `msg.sender` as the original user instead of changing it to the contract's own address.

### 3. Fixed-Point Solidity Math & Precision Safety
Solidity has no floating-point numbers, so every formula scales values to `1e18` and **multiplies before dividing**:
* Chainlink returns 8-decimal prices (`2000e8`), so `getUsdValueOfCollateral` multiplies by `ADDITIONAL_FEED_PRECISION` (`1e10`) before multiplying by the token amount and dividing by `PRECISION` (`1e18`). Multiplying first prevents small amounts like `0.05 WETH` (`5e16`) from truncating down to `0`.
* Because `_calculateHealthFactor` returns a `1e18`-scaled ratio, `MIN_HEALTH_FACTOR` is set to `1e18` (`1.0`).
* **Zero-Debt Guard:** If `totalDscMinted == 0`, `_calculateHealthFactor` returns `type(uint256).max` instead of dividing by zero. Without this guard, repaying `100%` of debt, withdrawing collateral with zero debt, or performing a full liquidation would revert with a Solidity panic.

### 4. Liquidation Game Theory & Self-Liquidation Guards
* **How Liquidators Get DSC:** Liquidators do not need to mint new DSC to liquidate someone—they buy circulating DSC from a DEX or borrow it via a zero-capital flash loan, burn it in `DSCEngine`, seize collateral at a `10%` discount, swap back to repay the loan, and pocket the spread. This removes circulating `DSC` supply while clearing bad debt.
* **Self-Liquidation Check:** At the end of `liquidate()`, `_revertIfHealthFactorIsBroken(msg.sender)` runs on the caller. This stops a broken user from self-liquidating their own vault to abuse the `10%` bonus unless their own Health Factor finishes safe (`>= 1e18`).

---

## 6. Honest Audit: Known Protocol Limitations

Every minimalist DeFi protocol makes trade-offs. Here are four real limitations in the current design:

1. **No Bad-Debt Backstop Below `100%–110%` Collateralization:**  
   If ETH or BTC crashes faster than liquidators can act and a vault falls below `110%` (or `100%`), paying `100%` of debt to receive `<= 100%` in collateral removes the `10%` profit margin. Liquidators won't take a loss, leaving unbacked bad debt in the system.
2. **No Stability Fees or Peg Stability Module (PSM):**  
   Unlike MakerDAO/Sky, `DSC` charges `0%` borrow interest and has no USDC/fiat PSM. If secondary-market demand pushes `DSC` off `$1.00`, the protocol relies purely on mint/redeem arbitrage rather than monetary-policy rate adjustments.
3. **Oracle Freeze Risk & Missing L2 / Negative-Price Checks:**  
   Even with a `3 hours` (`10,800s`) Chainlink staleness guard (tracked under planned `OracleLib.sol`), a frozen oracle feed halts minting, redemptions, and liquidations (`OracleLib__StalePrice`) because there is no fallback oracle. Current `DSCEngine.sol` directly reads `latestRoundData()`, assumes `price > 0`, and lacks an L2 sequencer uptime check.
4. **Fixed Collateral List, 18-Decimal Assumption & `burnFrom()` Gap:**  
   * `s_collateralTokens` is fixed at deployment; adding new collaterals requires redeploying, and looping through too many tokens raises gas in `getAccountCollateralValue()`.
   * `getUsdValueOfCollateral` and `getTokenAmountFromUsd` assume `18`-decimal ERC-20 collateral tokens. On Mainnet, real `WBTC` uses **`8` decimals**, so production deployment would need per-token decimal normalization.
   * `DecentralizedStableCoin` overrides `burn()` with `onlyOwner`, but `ERC20Burnable.burnFrom()` is not overridden with `onlyOwner`.

---

## 7. Tests & Gas Report (`29` Unit Tests + Fuzzing Roadmap)

### Test Suite Inventory

* **Unit Tests (`test/unit/DSCEngineTest.t.sol` — `29` passing tests):**
  * **Constructor (1):** `testRevertsIfTokenLengthDoesntMatchPriceFeeds`
  * **Price Feed Math (2):** `testGetUsdValueofCollateral`, `testGetTokenAmountFromUsd`
  * **Deposit Collateral (5):** `testRevertsIfCollateralZero`, `testRevertsWithUnapprovedCollateral`, `testCanDepositCollateralWithoutMinting`, `testCanDepositedCollateralAndGetAccountInfo`, `testRevertsIfTransferFromFails` (via `vm.mockCall`)
  * **Mint DSC (4):** `testRevertsIfMintAmountIsZero`, `testRevertsIfMintAmountBreaksHealthFactor`, `testCanMintDsc`, `testRevertIfMintFails` (via `MockFailedMintDSC`)
  * **Burn DSC (3):** `testRevertsIfBurnAmountIsZero`, `testCantBurnMoreThanUserHas`, `testCanBurnDsc`
  * **Redeem Collateral (4):** `testMustRedeemMoreThanZero`, `testCanRedeemCollateral`, `testRevertsIfRedeemAmountBreaksHealthFactor`, `testCanRedeemDepositedCollateralAndBurnDsc`
  * **Getters & Health Factor (6):** `testGetAccountCollateralValue`, `testGetCollateralBalanceOfUser`, `testGetLiquidationThreshold`, `testGetMinHealthFactor`, `testGetHealthFactor`, `testCalculateHealthFactorWithZeroDsc`
  * **Liquidation (4):** `testCantLiquidateGoodHealthFactor`, `testMustImproveHealthFactorOnLiquidation` (`105%` crash at `$1,050/ETH`), `testLiquidationPayoutIsCorrect`, `testUserStillHasSomeEthAfterLiquidation`

* **Stateful Fuzz / Invariant Tests *(Planned in `test/invariant/`)*:**
  * Configured in `foundry.toml` with `runs = 128`, `depth = 128` (`16,384` fuzzed calls per invariant), `fail_on_revert = false` (tighten to `true` once handler bounds are finalized).
  * **`Handler.t.sol`:** Bounded actor calling `depositCollateral`, `mintDsc` (tracking `usersWithCollateralDeposited`), `redeemCollateral`, and `updateCollateralPrice`.
  * **`InvariantsTest.t.sol`:**
    1. `invariant_protocolMustHaveMoreValueThanTotalSupply()` — total USD value of locked `WETH` + `WBTC` must strictly exceed `dsc.totalSupply()`.
    2. `invariant_gettersShouldNotRevert()` — all view getters must never revert across arbitrary protocol states.

### Average Gas Profile — Core `DSCEngine` Actions (`forge test --gas-report`)

```text
DSCEngine Function              Avg Gas    Visual Scale
------------------------------  ---------  ----------------------------------------
depositCollateralAndMintDsc       208,767  ████████████████████████████████████████
redeemCollateralByBurningDsc      180,887  ███████████████████████████████████
liquidate                         155,244  ██████████████████████████████
mintDSC                            87,131  █████████████████
redeemCollateral                   84,578  ████████████████
depositCollateral                  79,596  ███████████████
burnDSC                            56,581  ███████████
getHealthFactor                    49,312  █████████
getAccountinfo                     48,432  █████████
getAccountCollateralValue          46,012  █████████
```

<details>
<summary><strong>📊 View Full <code>forge test --gas-report</code> Tables (29 Unit Tests)</strong></summary>

<br />

#### Contract Deployment Sizes

| Contract | Deployment Cost | Deployment Size (bytes) |
| :--- | ---: | ---: |
| `src/DSCEngine.sol:DSCEngine` | `0` *(via `DeployDSC`)* | `8,761` |
| `src/DecentralizedStableCoin.sol:DecentralizedStableCoin` | `0` *(via `DeployDSC`)* | `6,414` |
| `script/DeployDSC.s.sol:DeployDSC` | `8,364,111` | `38,529` |
| `script/HelperConfig.s.sol:HelperConfig` | `0` | `20,612` |
| `test/mocks/MockV3Aggregator.sol:MockV3Aggregator` | `0` | `2,690` |
| `test/mocks/MockDSC-FailedMint.sol:MockFailedMintDSC` | `1,195,683` | `6,276` |
| `ERC20Mock` | `0` | `4,887` |

#### `DSCEngine` Function Gas Breakdown

| Function | Min | Avg | Median | Max | # Calls |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `depositCollateral` | `22,400` | `79,596` | `94,470` | `94,470` | `12` |
| `depositCollateralAndMintDsc` | `182,469` | `208,767` | `216,657` | `216,657` | `13` |
| `mintDSC` | `21,717` | `87,131` | `88,654` | `149,501` | `4` |
| `burnDSC` | `21,696` | `56,581` | `24,171` | `123,877` | `3` |
| `redeemCollateral` | `22,400` | `84,578` | `115,270` | `116,065` | `3` |
| `redeemCollateralByBurningDsc` | `180,887` | `180,887` | `180,887` | `180,887` | `1` |
| `liquidate` | `76,846` | `155,244` | `178,550` | `187,031` | `4` |
| `getAccountCollateralValue` | `46,012` | `46,012` | `46,012` | `46,012` | `1` |
| `getAccountinfo` | `48,432` | `48,432` | `48,432` | `48,432` | `2` |
| `getHealthFactor` | `49,312` | `49,312` | `49,312` | `49,312` | `1` |
| `getTokenAmountFromUsd` | `17,377` | `17,377` | `17,377` | `17,377` | `3` |
| `getUsdValueOfCollateral` | `17,467` | `17,467` | `17,467` | `17,467` | `3` |
| `getCollateralBalanceOfUser` | `3,225` | `3,225` | `3,225` | `3,225` | `3` |
| `calculateHealthFactor` | `867` | `1,294` | `1,294` | `1,721` | `2` |
| `getLiquidationBonus` | `399` | `399` | `399` | `399` | `2` |
| `getLiquidationPrecision` | `421` | `421` | `421` | `421` | `2` |
| `getLiquidationThreshold` | `355` | `355` | `355` | `355` | `1` |
| `getMinHealthFactor` | `355` | `355` | `355` | `355` | `2` |

#### `DecentralizedStableCoin`, Scripts & Mocks

| Contract | Function | Min | Avg | Median | Max | # Calls |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `DecentralizedStableCoin` | `approve` | `46,975` | `46,975` | `46,975` | `46,975` | `5` |
| `DecentralizedStableCoin` | `balanceOf` | `2,851` | `2,851` | `2,851` | `2,851` | `4` |
| `DeployDSC` | `run` | `8,118,743` | `8,118,743` | `8,118,743` | `8,118,743` | `29` |
| `HelperConfig` | `activeNetworkConfig` | `1,636` | `6,636` | `6,636` | `11,636` | `58` |
| `MockV3Aggregator` | `latestRoundData` | `1,930` | `8,351` | `9,930` | `9,930` | `76` |
| `MockV3Aggregator` | `updateAnswer` | `100,934` | `100,934` | `100,934` | `100,934` | `3` |
| `MockFailedMintDSC` | `transferOwnership` | `29,051` | `29,051` | `29,051` | `29,051` | `1` |
| `ERC20Mock` | `approve` | `46,928` | `46,929` | `46,928` | `46,940` | `24` |
| `ERC20Mock` | `balanceOf` | `2,850` | `2,850` | `2,850` | `2,850` | `3` |
| `ERC20Mock` | `mint` | `51,835` | `67,321` | `68,923` | `68,923` | `32` |

</details>

---

## 8. Repository Layout & Quickstart Commands

### Directory Structure

```text
Foundry-Defi-StableCoin/
├── src/
│   ├── DecentralizedStableCoin.sol       # ERC20Burnable + Ownable token (owned by DSCEngine)
│   ├── DSCEngine.sol                     # Core CDP vault, collateral accounting, mint/burn, liquidation
│   └── libraries/
│       └── OracleLib.sol                 # [Planned] Chainlink staleCheckLatestRoundData() (3h timeout)
├── script/
│   ├── DeployDSC.s.sol                   # Deploys DSC + DSCEngine & transfers ownership to DSCEngine
│   └── HelperConfig.s.sol                # Auto-selects Sepolia feeds/tokens or deploys local mocks
├── test/
│   ├── mocks/
│   │   ├── MockV3Aggregator.sol          # Local Chainlink price feed simulator
│   │   └── MockDSC-FailedMint.sol        # Mock token returning false on mint()
│   ├── unit/
│   │   └── DSCEngineTest.t.sol           # 29 unit tests covering full engine surface
│   └── invariant/
│       ├── Handler.t.sol                 # [Planned] Bounded stateful fuzz actor (currently stubbed)
│       └── InvariantsTest.t.sol          # [Planned] Protocol solvency & getter invariants (setUp only)
├── docs/index.html                       # Live interactive Chainlink simulator (GitHub Pages)
├── img/dsc_showcase.svg                  # Unified live-synced README showcase banner (+ SVG assets)
├── .github/workflows/test.yml            # CI: forge fmt, forge build --sizes, forge test
├── Design.md                             # Concise protocol design notes
├── foundry.toml                          # Solc config, remappings & invariant test settings
└── LICENSE                               # MIT License
```

<details>
<summary><strong>📜 Complete Contract Interface & Custom Errors Summary</strong></summary>

<br />

* **`DecentralizedStableCoin.sol`:**
  * Functions: `mint(address _to, uint256 _amount)` (`onlyOwner`), `burn(uint256 _amount)` (`override onlyOwner`)
  * Custom Errors (3): `DecentralizedStableCoin__MustBeMoreThanZero`, `DecentralizedStableCoin__BurnAmountExceedsBalance`, `DecentralizedStableCoin__ZeroAddressNotApplicable`
* **`DSCEngine.sol`:**
  * Core Actions: `depositCollateralAndMintDsc`, `depositCollateral`, `redeemCollateralByBurningDsc`, `redeemCollateral`, `mintDSC`, `burnDSC`, `liquidate`
  * Internal Helpers: `_burnDsc`, `_redeemCollateral`, `_getAccountInformation`, `_healthFactor`, `_calculateHealthFactor`, `_revertIfHealthFactorIsBroken`
  * View Getters: `getHealthFactor`, `getAccountinfo`, `calculateHealthFactor`, `getTokenAmountFromUsd`, `getAccountCollateralValue`, `getUsdValueOfCollateral`, `getCollateralBalanceOfUser`, `getCollateralTokens`, `getCollateralTokenPriceFeed`, `getLiquidationThreshold`, `getLiquidationBonus`, `getLiquidationPrecision`, `getMinHealthFactor`, `getPrecision`, `getDsc`
  * Custom Errors (8): `DSCEngine__NeedsMoreThanZero`, `DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength`, `DSCEngine__NotAllowedToken`, `DSCEngine__TransferFailed`, `DSCEngine__BreaksHealthFactor(uint256)`, `DSCEngine__MintFailed`, `DSCEngine__HealthFactorOk`, `DSCEngine__HealthFactorNotImproved`

</details>

### Build, Test & Deploy

```bash
# Build contracts
forge build

# Run full test suite
forge test

# Run tests with stack traces & gas report
forge test -vvvv
forge test --gas-report

# Check test coverage & save gas snapshot
forge coverage
forge snapshot

# Format Solidity code
forge fmt

# Deploy locally on Anvil
forge script script/DeployDSC.s.sol

# Deploy & verify on Sepolia Testnet (load .env first so shell vars resolve)
source .env
forge script script/DeployDSC.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast --verify -vvvv
```

---

## License & Acknowledgements

* **License:** MIT
* **Acknowledgements:** Written and documented by **Yuvraj Singh**, built with guidance from **Patrick Collins** and the **Cyfrin Updraft** Foundry curriculum.
