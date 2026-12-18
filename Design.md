# Protocol Design Notes — Decentralized StableCoin (`DSC`)

Original architectural outline for an exogenous, algorithmic, USD-pegged stablecoin inspired by MakerDAO's core CDP mechanics without governance or stability fees:

1. **Relative Stability — Anchored to `$1.00` USD**
   - Integrate Chainlink Price Feeds (`WETH/USD`, `WBTC/USD`).
   - Normalize 8-decimal oracle feeds (`1e8`) with `1e10` scaling to value 18-decimal collateral tokens in USD.
2. **Stability Mechanism — Algorithmic & Decentralized Minting**
   - Minting `DSC` is strictly restricted to `DSCEngine` via `Ownable`.
   - Positions can only borrow up to half their USD collateral value (`LIQUIDATION_THRESHOLD = 50`, enforcing a `200%` overcollateralization floor).
   - Anyone can liquidate positions whose Health Factor drops below `1e18` (`1.0`) for a `10%` collateral bonus.
3. **Exogenous Collateral — Independent Crypto Backing**
   - `WETH` (Wrapped Ether)
   - `WBTC` (Wrapped Bitcoin)
