# NodeSwap Contract Call Relationship Diagram

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                      NodeSwap Protocol                        │
│                    Call Relationship Diagram                    │
└─────────────────────────────────────────────────────────────────┘
```

---

## 1. Contract Hierarchy & Inheritance

```
                    ┌─────────────────┐
                    │   PositionManager│ (Top-level manager)
                    │   (Skeleton)    │
                    └────────┬────────┘
                             │ uses
                             ▼
                    ┌─────────────────┐
                    │   PoolManager   │ (Extends Factory)
                    └────────┬────────┘
                             │ inherits
                             ▼
                    ┌─────────────────┐
                    │   PoolFactory   │ (Base contract)
                    └────────┬────────┘
                             │ creates/manages
                             ▼
                    ┌─────────────────┐
                    │      Pool       │ (Core contract)
                    └─────────────────┘
```

---

## 2. Dependency Graph

### Import Dependencies

```
Pool.sol
├── ./PositionManager.sol (⚠️ Circular import warning)
├── @uniswap/v3-core/contracts/libraries/TickMath.sol
├── @uniswap/v3-core/contracts/libraries/SqrtPriceMath.sol
├── @uniswap/v3-core/contracts/libraries/FullMath.sol
├── @uniswap/v3-core/contracts/libraries/FixedPoint128.sol
├── @uniswap/v3-core/contracts/libraries/LiquidityMath.sol
├── @uniswap/v3-core/contracts/interfaces/IERC20.sol
└── @openzeppelin/contracts/utils/TransferHelper.sol

PoolFactory.sol
└── ./Pool.sol

PoolManager.sol
├── ./Pool.sol
└── ./PoolFactory.sol

PositionManager.sol
├── ./PoolFactory.sol
└── ./PoolManager.sol
```

---

## 3. Contract Creation Flow

### CREATE2 Pool Creation Flow

```
User/Caller
    │
    ▼
┌─────────────────────────────────────────────────────────────┐
│ PoolManager.createAndInitializePoolIfNecessary()          │
│   Parameters:                                            │
│   - tokenA, tokenB                                       │
│   - tickLower, tickUpper                                 │
│   - fee                                                  │
│   - tick, sqrtPriceX96                                   │
└────────────────────┬────────────────────────────────────┘
                     │ calls
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ PoolFactory.CreatePool()                                  │
│   1. Sort tokens (tokenA, tokenB) → (token0, token1)     │
│   2. Check existing pool with same parameters             │
│   3. If exists → return existing pool                     │
│   4. If not exist → CREATE2 new Pool                     │
│      Salt: keccak256(token0, token1, tickLower,          │
│                     tickUpper, fee)                       │
│   5. newPool.initialize(0, 0)  ← Default values          │
│   6. pools[token0][token1].push(newPool)                 │
│   7. Emit PoolCreated event                               │
└────────────────────┬────────────────────────────────────┘
                     │ returns pool address
                     │
                     │ ───────────────────────────────────┐
                     │                                  │
                     ▼                                  │
        Pool created                              Pool already exists
                     │                                  │
                     │ checks initialized?                │
                     ▼                                  │
            Pool.initialized() == false                   │
                     │                                  │
                     └────────────────────┬───────────────┘
                                          │ Yes
                                          ▼
                      ┌─────────────────────────────────────────────────────────┐
                      │ PoolManager re-initializes pool with real params       │
                      │   poolInstance.initialize(                            │
                      │     tokenA < tokenB ? tokenA : tokenB,               │
                      │     tokenA < tokenB ? tokenB : tokenA,               │
                      │     pools[...].length - 1,                           │
                      │     fee, tickLower, tickUpper, tick, sqrtPriceX96   │
                      │   )                                                  │
                      └─────────────────────────────────────────────────────────┘
                                          │
                                          ▼
                     Pairs.push({token0, token1})  if index == 0
```

---

## 4. Core Function Call Flows

### 4.1 Mint Liquidity Flow

```
Liquidity Provider (User)
    │
    │ Approve tokens to Pool
    ▼
┌─────────────────────────────────────────────────────────────┐
│ Pool.mint(recipient, amount, data)                        │
├─────────────────────────────────────────────────────────────┤
│ 1. require(amount > 0)                                    │
│ 2. Create ModifyPositionParams:                           │
│    - owner: recipient                                      │
│    - liquidityDelta: +int128(amount)                       │
│ 3. Call _modifyPosition(params)                           │
│    └──> Returns (amount0, amount1)                        │
│ 4. Get balance0Before, balance1Before                     │
│ 5. Call IMintCallback.mintCallback(amount0, amount1, data)│
│    ┌────────────────────────────────────────────────┐      │
│    │ External Callback (e.g., PositionManager)      │      │
│    │ - Transfer amount0 token0 to Pool             │      │
│    │ - Transfer amount1 token1 to Pool             │      │
│    └────────────────────────────────────────────────┘      │
│ 6. Verify: balance0() >= balance0Before + amount0         │
│    Verify: balance1() >= balance1Before + amount1         │
│ 7. Emit Mint(event)                                       │
└─────────────────────────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ Pool._modifyPosition(params) [INTERNAL]                    │
├─────────────────────────────────────────────────────────────┤
│ 1. Calculate amount0 using SqrtPriceMath.getAmount0Delta()   │
│ 2. Calculate amount1 using SqrtPriceMath.getAmount1Delta()   │
│ 3. Get position: balances[params.owner]                    │
│ 4. Calculate fees:                                         │
│    - tokensOwed0 = liquidity * (feeGrowthGlobal0X128 -     │
│                          feeGrowthInside0LastX128) / Q128  │
│    - tokensOwed1 = liquidity * (feeGrowthGlobal1X128 -     │
│                          feeGrowthInside1LastX128) / Q128  │
│ 5. Update fee snapshots:                                   │
│    - feeGrowthInside0LastX128 = feeGrowthGlobal0X128      │
│    - feeGrowthInside1LastX128 = feeGrowthGlobal1X128      │
│ 6. Accumulate tokensOwed                                   │
│ 7. Update pool liquidity:                                   │
│    - liquidity = LiquidityMath.addDelta(liquidity, delta)   │
│ 8. Update position liquidity                                │
│ 9. Return (amount0, amount1)                              │
└─────────────────────────────────────────────────────────────┘
```

### 4.2 Burn Liquidity Flow

```
Liquidity Provider (User)
    │
    ▼
┌─────────────────────────────────────────────────────────────┐
│ Pool.burn(amount)                                        │
├─────────────────────────────────────────────────────────────┤
│ 1. require(amount > 0)                                    │
│ 2. Create ModifyPositionParams:                           │
│    - owner: msg.sender                                    │
│    - liquidityDelta: -int128(amount)  ← Negative!         │
│ 3. Call _modifyPosition(params)                           │
│    └──> Returns (amount0Int, amount1Int) - Negative values│
│ 4. Convert to positive:                                   │
│    - amount0 = uint256(-amount0Int)                       │
│    - amount1 = uint256(-amount1Int)                       │
│ 5. Add to tokensOwed (fees + principal):                  │
│    - positions[msg.sender].tokensOwed0 += amount0          │
│    - positions[msg.sender].tokensOwed1 += amount1          │
│ 6. Emit Burn(event)                                       │
└─────────────────────────────────────────────────────────────┘
                     │
                     ▼ (calls internal)
┌─────────────────────────────────────────────────────────────┐
│ Pool._modifyPosition(params) [INTERNAL]                    │
│    (Same flow as mint, but with negative delta)            │
│    - Calculates amount0, amount1 to return                  │
│    - Updates fee calculations                              │
│    - Decreases pool and position liquidity                 │
│    - Returns negative amounts (to be returned)              │
└─────────────────────────────────────────────────────────────┘
```

### 4.3 Collect Fees Flow

```
Position Owner (User)
    │
    ▼
┌─────────────────────────────────────────────────────────────┐
│ Pool.collect(recipient, amount0Requested, amount1Requested)│
├─────────────────────────────────────────────────────────────┤
│ 1. Get position: balances[msg.sender]                    │
│ 2. Calculate actual amounts:                              │
│    - amount0 = min(amount0Requested, tokensOwed0)         │
│    - amount1 = min(amount1Requested, tokensOwed1)         │
│ 3. If amount0 > 0:                                       │
│    - position.tokensOwed0 -= amount0                      │
│    - TransferHelper.safeTransfer(token0, recipient, amount0)│
│ 4. If amount1 > 0:                                       │
│    - position.tokensOwed1 -= amount1                      │
│    - TransferHelper.safeTransfer(token1, recipient, amount1)│
│ 5. Emit Collect(event)                                    │
└─────────────────────────────────────────────────────────────┘
```

### 4.4 Swap Flow

```
Trader (User)
    │
    │ Approve input token to Pool
    ▼
┌─────────────────────────────────────────────────────────────┐
│ Pool.swap(recipient, zeroForOne, amountSpecified,         │
│          sqrtPriceLimitX96, data)                          │
├─────────────────────────────────────────────────────────────┤
│ 1. require(amountSpecified != 0)                          │
│ 2. Validate price limits (sqrtPriceLimitX96)              │
│ 3. Determine exactInput = (amountSpecified > 0)           │
│ 4. Initialize SwapState structure                          │
│ 5. Calculate price limits:                                 │
│    - sqrtPriceX96Lower = TickMath.getSqrtPriceAtTick(tickLower)│
│    - sqrtPriceX96Upper = TickMath.getSqrtPriceAtTick(tickUpper)│
│    - sqrtPriceX96PoolLimit = based on zeroForOne           │
│ 6. Call SwapMath.computeSwapStep() ⚠️ (Not implemented)    │
│    └──> Returns:                                          │
│        - state.sqrtPriceX96 (new price)                   │
│        - state.amountIn                                   │
│        - state.amountOut                                  │
│        - state.feeAmount                                  │
│ 7. Update pool price:                                     │
│    - sqrtPriceX96 = state.sqrtPriceX96                    │
│    - tick = TickMath.getTickAtSqrtPrice(new price)        │
│ 8. Calculate fee growth:                                 │
│    - feeGrowthGlobalX128 += feeAmount * Q128 / liquidity  │
│ 9. Update feeGrowthGlobal0X128 or feeGrowthGlobal1X128  │
│ 10. Calculate final amounts (amount0, amount1)             │
└────────────────────┬────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ Callback & Transfer Phase                                 │
│                                                             │
│ IF zeroForOne (swap token0 → token1):                     │
│   1. Get balance0Before                                   │
│   2. Call ISwapCallback.swapCallback(amount0, amount1, data)│
│      ┌────────────────────────────────────────────────┐     │
│      │ External Callback (e.g., SwapRouter)           │     │
│      │ - Transfer amount0 token0 to Pool             │     │
│      └────────────────────────────────────────────────┘     │
│   3. Verify: balance0Before + amount0 <= balance0()        │
│   4. IF amount1 < 0:                                      │
│      - TransferHelper.safeTransfer(token1, recipient, -amount1)│
│                                                             │
│ ELSE (swap token1 → token0):                              │
│   1. Get balance1Before                                   │
│   2. Call ISwapCallback.swapCallback(amount0, amount1, data)│
│      ┌────────────────────────────────────────────────┐     │
│      │ External Callback (e.g., SwapRouter)           │     │
│      │ - Transfer amount1 token1 to Pool             │     │
│      └────────────────────────────────────────────────┘     │
│   3. Verify: balance1Before + amount1 <= balance1()        │
│   4. IF amount0 < 0:                                      │
│      - TransferHelper.safeTransfer(token0, recipient, -amount0)│
│                                                             │
│ Emit Swap(event)                                            │
└─────────────────────────────────────────────────────────────┘
```

### 4.5 Query Pools Flow

```
User/Client
    │
    ▼
┌─────────────────────────────────────────────────────────────┐
│ PoolManager.GetALLPools()                                 │
├─────────────────────────────────────────────────────────────┤
│ 1. Calculate total pools count:                            │
│    FOR each pair in pairs:                                 │
│      length += pools[pair.token0][pair.token1].length      │
│                                                             │
│ 2. Create PoolInfo[] memory array of size 'length'         │
│                                                             │
│ 3. FOR each pair in pairs:                                │
│     FOR each pool in pools[pair.token0][pair.token1]:      │
│       poolAddresses[j] = pool address                       │
│       poolInfo = {                                         │
│         pool: poolAddresses[j]                             │
│         token0: pairs[i].token0                            │

│         token1: pairs[i].token1                            │
│         index: Pool(pool).index()                          │
│         fee: uint24(Pool(pool).fee())                     │
│         feeProtocol: 0  ⚠️ Not defined                    │
│         tickLower: Pool(pool).tickLower()                  │
│         tickUpper: Pool(pool).tickUpper()                  │
│         tick: Pool(pool).tick()                           │
│         sqrtPriceX96: Pool(pool).sqrtPriceX96()            │
│         liquidity: Pool(pool).liquidity()                  │
│       }                                                   │
│       index++                                             │
│                                                             │
│ 4. Return allPools array                                  │
└─────────────────────────────────────────────────────────────┘
```

---

## 5. Data Flow Diagram

### Liquidity Flow

```
┌──────────────┐      Mint      ┌──────────────┐
│  Liquidity   │ ──────────>   │   Pool       │
│  Provider    │ <──────────    │              │
│              │  Callback      │              │
└──────────────┘                └──────┬───────┘
                                      │
                                      │ Store position
                                      ▼
                               ┌──────────────┐
                               │  Position    │
                               │  (balances)  │
                               └──────────────┘
```

### Fee Flow

```
Swap Activity
    │
    ▼
┌──────────────┐
│    Pool      │ ← feeGrowthGlobalX128 accumulates
│              │
└──────┬───────┘
       │ _modifyPosition
       ▼
┌──────────────┐
│  Position    │ ← Calculate:
│              │   tokensOwed = liquidity * (global - snapshot)
└──────┬───────┘
       │
       │ collect()
       ▼
┌──────────────┐
│   Transfer   │ → Position Owner
└──────────────┘
```

### Swap Flow

```
Trader                    Pool                  Pools
  │                        │                      │
  │  1. swap()            │                      │
  ├───────────────────────>│                      │
  │                        │                      │
  │                        │  2. computeSwapStep  │
  │                        ├─────────────────────>│
  │                        │                      │
  │                        │  3. Return amounts   │
  │                        │<─────────────────────┤
  │                        │                      │
  │  4. swapCallback()    │                      │
  │<───────────────────────┤                      │
  │                        │                      │
  │  5. Transfer token    │                      │
  ├───────────────────────>│                      │
  │                        │                      │
  │  6. Receive token     │                      │
  │<───────────────────────┤                      │
```

---

## 6. State Changes Summary

### Pool State Changes per Function

| Function | Liquidity | Price | Fee Growth | Position Liquidity | Tokens Owed |
|----------|-----------|-------|------------|-------------------|-------------|
| mint()   | +         | No    | Updates    | +                 | + (fees)    |
| burn()   | -         | No    | Updates    | -                 | + (principal+fees) |
| collect()| No        | No    | No         | No                | -           |
| swap()   | No        | Yes   | Updates    | No                | No          |

---

## 7. External Dependencies

### Library Calls

```
Pool Contract →
├── TickMath.getTickAtSqrtPrice()
├── TickMath.getSqrtRatioAtTick()
├── SqrtPriceMath.getAmount0Delta()
├── SqrtPriceMath.getAmount1Delta()
├── FullMath.mulDiv()
├── FixedPoint128.Q128
├── LiquidityMath.addDelta()
└── SwapMath.computeSwapStep() ⚠️ Not defined

Pool Manager →
└── Pool contract public function calls
    ├── .initialized()
    ├── .token0(), .token1()
    ├── .index()
    ├── .fee()
    ├── .tickLower(), .tickUpper()
    ├── .tick()
    ├── .sqrtPriceX96()
    └── .liquidity()
```

### Callback Interfaces (Not Implemented)

```
Pool expects:
├── IMintCallback.mintCallback(amount0, amount1, data)
└── ISwapCallback.swapCallback(amount0, amount1, data)
```

---

## 8. Critical Call Paths

### Path 1: Complete Liquidity Lifecycle

```
createAndInitializePoolIfNecessary()
    ↓
CreatePool()
    ↓
new Pool (CREATE2)
    ↓
initialize()
    ↓
mint()
    ↓
_modifyPosition() × N
    ↓
collect() × N
    ↓
burn()
    ↓
_modifyPosition() × N
    ↓
collect()
```

### Path 2: Swap Lifecycle

```
createAndInitializePoolIfNecessary()
    ↓
mint() × N (Provide liquidity)
    ↓
swap() × N (Multiple swaps accumulate fees)
    ↓
collect() (Liquidity providers collect fees)
```

---

## 9. Security & Reentrancy Considerations

### Callback Pattern

```
Pool.caller()
    ↓
Pool.mint() / Pool.swap()
    ↓
[CALLBACK] → External Contract
    ↓
External Contract executes
    ↓
External Contract → Pool (Reentrancy possible!)
```

**⚠️ Reentrancy Risk**: The callback pattern in `mint()` and `swap()` creates reentrancy risks.

**Current Protection**:
- Balance checks before/after callbacks
- State updates before callback execution

**Missing Protection**:
- No `nonReentrant` modifier
- No reentrancy guard implementation

---

## 10. Known Issues in Call Flow

### 1. Circular Import
```
Pool.sol imports PositionManager.sol
PositionManager.sol imports PoolManager.sol
PoolManager.sol imports Pool.sol
```

### 2. Missing Implementations
- `SwapMath` library referenced but not defined
- `IMintCallback` interface referenced but not defined
- `ISwapCallback` interface referenced but not defined

### 3. Variable Inconsistency
- `balances` mapping used in `_modifyPosition()`
- `positions` mapping used in `collect()` and `burn()`
- Should be consistent

---

## 11. Mermaid Call Flow Diagram

```mermaid
sequenceDiagram
    participant User
    participant PoolManager as PoolManager
    participant Factory as PoolFactory
    participant Pool as Pool
    participant Callback as Callback/Roter

    User->>PoolManager: createAndInitializePoolIfNecessary()
    PoolManager->>Factory: CreatePool()
    Factory->>Factory: CREATE2 Pool
    Factory->>Pool: initialize(0, 0)
    Factory-->>PoolManager: pool address
    PoolManager->>Pool: initialize(real params)
    Pool-->>User: Pool created

    User->>Pool: mint(recipient, amount, data)
    Pool->>Pool: _modifyPosition()
    Pool-->>Pool: amount0, amount1
    Pool->>Callback: mintCallback(amount0, amount1)
    Callback->>Pool: Transfer tokens
    Pool-->>User: Mint complete

    User->>Pool: swap(recipient, zeroForOne, ...)
    Pool->>Pool: computeSwapStep()
    Pool->>Callback: swapCallback(amount0, amount1)
    Callback->>Pool: Transfer input token
    Pool->>User: Transfer output token
    Pool-->>User: Swap complete

    User->>Pool: collect(recipient, amount0, amount1)
    Pool->>User: Transfer tokens
    Pool-->>User: Collect complete

    User->>Pool: burn(amount)
    Pool->>Pool: _modifyPosition()
    Pool-->>User: Burn complete
```

---

## Conclusion

This diagram illustrates the complete call relationship in the NodeSwap protocol. The architecture follows a factory pattern with concentrated liquidity mechanics, similar to Uniswap V3. However, several issues need to be addressed:

1. **Missing callback interfaces** - IMintCallback, ISwapCallback
2. **Missing SwapMath library** - Referenced but not implemented
3. **Variable inconsistency** - `balances` vs `positions`
4. **Reentrancy protection** - Needs implementation
5. **Circular import** - Pool ↔ PositionManager

For production deployment, all missing components must be implemented and security audits should be conducted.
