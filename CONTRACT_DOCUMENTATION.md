# NodeSwap Contract Documentation

## Overview

NodeSwap is a decentralized AMM (Automated Market Maker) protocol inspired by Uniswap V3, built on Ethereum using Solidity ^0.8.28. It provides concentrated liquidity, fee collection, and token swapping functionality with customizable price ranges.

## Architecture

The protocol consists of four main contracts:

1. **Pool.sol** - Core liquidity pool contract
2. **PoolFactory.sol** - Factory for creating and managing pools
3. **PoolManager.sol** - Manager contract extending factory with pool query functionality
4. **PositionManager.sol** - Position management contract (skeleton, under development)

---

## Contract Details

### 1. Pool Contract

**Purpose**: Core liquidity pool implementing concentrated liquidity mechanics with customizable price ranges.

**Key Features**:
- Tick-based price range system (tickLower, tickUpper)
- Fee tracking and distribution
- Liquidity provision and removal
- Token swapping with slippage protection
- Position-based fee accumulation

**State Variables**:
```solidity
bool initialized                    // Pool initialization status
address token0                      // First token in pair
address token1                      // Second token in pair
uint32 index                        // Pool index
int24 fee                           // Fee tier (in basis points)
int24 tickLower                     // Lower price tick bound
int24 tickUpper                     // Upper price tick bound
int24 tick                          // Current price tick
uint160 sqrtPriceX96               // Current price (sqrt format)
uint128 liquidity                   // Active liquidity in pool
uint256 feeGrowthGlobal0X128       // Cumulative fee growth for token0
uint256 feeGrowthGlobal1X128       // Cumulative fee growth for token1
```

**Position Structure**:
```solidity
struct Position {
    uint128 liquidity                    // Liquidity owned by position
    uint128 tokensOwed0                  // Withdrawable token0 (fees)
    uint128 tokensOwed1                  // Withdrawable token1 (fees)
    uint256 feeGrowthInside0LastX128    // Fee snapshot for token0
    uint256 feeGrowthInside1LastX128    // Fee snapshot for token1
}
```

#### Core Functions

##### `initialize()`
Initializes the pool with token addresses, fee tier, and price range.

**Parameters**:
- `_token0`: First token address
- `_token1`: Second token address
- `_index`: Pool index
- `_fee`: Fee tier (int24, typically 500-3000)
- `_tickLower`: Lower tick bound
- `_tickUpper`: Upper tick bound
- `_tick`: Initial tick
- `_sqrtPriceX96`: Initial price in sqrt format

**Validation**: Requires initial price to be within [tickLower, tickUpper)

---

##### `mint(recipient, amount, data)`
Adds liquidity to the pool and creates/updates a position.

**Parameters**:
- `recipient`: Address receiving the liquidity position
- `amount`: Amount of liquidity to add
- `data`: Callback data for token transfer

**Returns**: `(amount0, amount1)` - Token amounts required

**Mechanism**:
1. Calculates required token amounts using SqrtPriceMath
2. Calls `mintCallback` to transfer tokens from caller
3. Verifies token receipt
4. Updates position and pool liquidity
5. Accumulates fees

**Events**: `Mint(sender, recipient, amount, amount0, amount1)`

---

##### `burn(amount)`
Removes liquidity from the position.

**Parameters**:
- `amount`: Amount of liquidity to remove

**Returns**: `(amount0, amount1)` - Token amounts to be returned

**Mechanism**:
1. Calculates token amounts to return
2. Updates position liquidity (decrease)
3. Updates pool liquidity (decrease)
4. Calculates and accumulates fees
5. Adds returned tokens to `tokensOwed`

**Events**: `Burn(sender, amount, amount0, amount1)`

---

##### `collect(recipient, amount0Requested, amount1Requested)`
Collects accumulated fees from a position.

**Parameters**:
- `recipient`: Address to receive collected fees
- `amount0Requested`: Maximum token0 to collect
- `amount1Requested`: Maximum token1 to collect

**Returns**: `(amount0, amount1)` - Actual amounts collected

**Mechanism**:
1. Reads position's accumulated fees
2. Transfers fees to recipient
3. Decrements position's owed amounts

**Events**: `Collect(sender, recipient, amount0, amount1)`

---

##### `swap(recipient, zeroForOne, amountSpecified, sqrtPriceLimitX96, data)`
Executes a token swap within the pool's price range.

**Parameters**:
- `recipient`: Address receiving output tokens
- `zeroForOne`: Direction (true = token0→token1, false = token1→token0)
- `amountSpecified`: Swap amount (positive = input, negative = output)
- `sqrtPriceLimitX96`: Price limit for slippage protection
- `data`: Callback data for token transfer

**Returns**: `(amount0, amount1)` - Net token changes (can be negative)

**Mechanism**:
1. Validates price limits
2. Calculates swap parameters using SwapMath
3. Updates pool price and tick
4. Calculates and accumulates fees
5. Calls `swapCallback` to transfer input tokens
6. Transfers output tokens to recipient

**Events**: `Swap(sender, recipient, amount0, amount1, sqrtPriceX96, liquidity, tick)`

---

##### `_modifyPosition(params)` (Private)
Internal function to handle position modifications.

**Mechanism**:
1. Calculates token delta for liquidity change
2. Updates fee calculations for position
3. Updates position and pool liquidity

---

##### `balance0()` / `balance1()`
View functions to query pool token balances.

**Note**: `balance0()` uses staticcall for safety, `balance1()` uses direct call.

---

### 2. PoolFactory Contract

**Purpose**: Factory contract for creating and managing liquidity pools.

**State Variables**:
```solidity
mapping(address => mapping(address => address[])) public pools
// Maps (token0, token1) → array of pool addresses
```

**Events**:
- `PoolCreated(token0, token1, pool, fee, tickLower, tickUpper)`

#### Core Functions

##### `sortTokens(tokenA, tokenB)` (Internal)
Orders token addresses to ensure consistent mapping keys.

**Returns**: `(token0, token1)` where `token0 < token1`

---

##### `getPool(tokenA, tokenB, index)`
Retrieves a specific pool address.

**Parameters**:
- `tokenA`: First token address
- `tokenB`: Second token address
- `index`: Pool index in the array

**Returns**: Pool address

**Validation**: Rejects identical or zero addresses

---

##### `CreatePool(tokenA, tokenB, tickLower, tickUpper, fee)`
Creates a new pool with specified parameters.

**Parameters**:
- `tokenA`: First token
- `tokenB`: Second token
- `tickLower`: Lower price bound
- `tickUpper`: Upper price bound
- `fee`: Fee tier

**Returns**: New pool address

**Mechanism**:
1. Sorts tokens
2. Checks for existing pool with same parameters
3. Creates new pool using CREATE2 with deterministic salt
4. Initializes pool with default values (tick=0, sqrtPriceX96=0)
5. Stores pool address in mapping
6. Emits PoolCreated event

**CREATE2 Salt**: `keccak256(token0, token1, tickLower, tickUpper, fee)`

---

### 3. PoolManager Contract

**Purpose**: Extends PoolFactory with pool query and initialization management.

**Inheritance**: `is PoolFactory`

**State Variables**:
```solidity
Pair[] public pairs  // Array of token pairs with pools
```

**Structures**:
```solidity
struct Pair {
    address token0
    address token1
}

struct PoolInfo {
    address pool
    address token0
    address token1
    uint32 index
    uint24 fee
    uint8 feeProtocol      // Reserved (always 0)
    int24 tickLower
    int24 tickUpper
    int24 tick
    uint160 sqrtPriceX96
    uint128 liquidity
}
```

#### Core Functions

##### `GetALLPools()`
Retrieves information about all pools in the system.

**Returns**: Array of `PoolInfo` structures containing pool details

**Mechanism**:
1. Iterates through all pairs
2. Queries pool addresses from factory
3. Retrieves pool state variables
4. Returns comprehensive pool information

---

##### `createAndInitializePoolIfNecessary(tokenA, tokenB, ...)`
Creates and optionally initializes a pool.

**Parameters**:
- `tokenA`, `tokenB`: Token pair
- `tickLower`, `tickUpper`: Price range
- `fee`: Fee tier
- `tick`: Initial tick
- `sqrtPriceX96`: Initial price

**Returns**: Pool address

**Mechanism**:
1. Creates pool using `CreatePool()`
2. If pool not initialized:
   - Initializes with actual parameters
   - Adds pair to `pairs` array if first pool

**Note**: Works around factory's default initialization by re-initializing with real parameters.

---

### 4. PositionManager Contract

**Purpose**: Manages liquidity positions (currently a skeleton, under development).

**State Variables**:
```solidity
PoolManager public poolManager
mapping(uint256 => PositionInfo) public positions
```

**Structure**:
```solidity
struct PositionInfo {
    address owner
    address token0
    address token1
    uint32 index
    int24 tickLower
    int24 tickUpper
    uint256 tokensOwed0
    uint256 tokensOwed1
}
```

**Status**: Contract structure defined but implementation incomplete.

---

## Dependencies

### External Libraries (Uniswap V3 Core)
- **TickMath**: Convert between tick and sqrtPriceX96
- **SqrtPriceMath**: Calculate token amounts for liquidity
- **FullMath**: High-precision arithmetic
- **FixedPoint128**: Fixed-point number operations
- **LiquidityMath**: Liquidity addition/subtraction

### OpenZeppelin
- **TransferHelper**: Safe token transfers

### Required Interfaces (Not Implemented)
- `IMintCallback`: Callback for mint operations
- `ISwapCallback`: Callback for swap operations
- `SwapMath`: Swap calculations

---

## Key Concepts

### Concentrated Liquidity
Unlike traditional AMMs, liquidity providers can specify a price range (tickLower to tickUpper). Liquidity only provides efficiency when the current price is within this range.

### Ticks and Pricing
- **Tick**: Integer representing log-scale price steps
- **sqrtPriceX96**: Square root of price scaled by 2^96
- Formula: `price = (1.0001)^tick`

### Fee Mechanism
- Fees accumulate in `feeGrowthGlobal0X128` and `feeGrowthGlobal1X128`
- Positions track fee snapshots on modification
- Fee calculation: `tokensOwed = liquidity * (global - snapshot) / Q128`

### CREATE2 Pool Creation
Pools are created deterministically using CREATE2, allowing pool addresses to be calculated off-chain before deployment.

---

## Workflow Examples

### Creating a Pool
1. Call `PoolManager.createAndInitializePoolIfNecessary()`
2. Factory creates pool with CREATE2
3. Manager initializes with real price parameters
4. Pool ready for liquidity provision

### Adding Liquidity
1. Approve tokens to Pool
2. Call `Pool.mint(recipient, liquidityAmount, data)`
3. Pool calculates required token amounts
4. Callback transfers tokens from user
5. Position created/updated

### Swapping Tokens
1. Approve input token to Pool
2. Call `Pool.swap(recipient, zeroForOne, amount, priceLimit, data)`
3. Pool calculates swap output
4. Callback transfers input token
5. Pool transfers output token to recipient

### Collecting Fees
1. Call `Pool.collect(recipient, amount0, amount1)`
2. Pool transfers accumulated fees
3. Position's owed amounts reduced

---

## Security Considerations

### Known Issues
1. **Variable naming inconsistency**: `positions` vs `balances` mapping in Pool.sol
2. **Missing interfaces**: IMintCallback, ISwapCallback, SwapMath not defined
3. **Initialization conflict**: PoolFactory initializes with (0,0), PoolManager re-initializes
4. **Type conversion risks**: int128(uint128) could overflow

### Recommended Improvements
1. Define all required interfaces
2. Implement comprehensive access controls
3. Add reentrancy guards
4. Implement oracle for price feeds
5. Add emergency pause mechanism
6. Implement position NFT standard (ERC721)
7. Add comprehensive testing
8. Implement circuit breakers for extreme price movements

---

## Gas Optimization Notes

1. Balance checking uses staticcall for token0 (more gas efficient)
2. CREATE2 reduces deployment costs for known addresses
3. Packing structs for optimal storage layout
4. Unchecked math where overflow is impossible

---

## Future Development Roadmap

- [ ] Complete PositionManager implementation
- [ ] Implement ERC721 NFT positions
- [ ] Add multi-hop swap routing
- [ ] Implement range orders
- [ ] Add governance features
- [ ] Deploy oracle system
- [ ] Implement concentrated liquidity visualization
- [ ] Add flash loan support

---

## License

SPDX-License-Identifier: UNLICENSED

---

## Conclusion

NodeSwap provides a foundation for concentrated liquidity AMM functionality. While inspired by Uniswap V3, it's a simplified implementation that requires additional development, testing, and security auditing before production use.

For questions or contributions, please refer to the project repository.
