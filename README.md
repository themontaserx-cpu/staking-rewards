# Staking Rewards

A Solidity staking contract that distributes ERC-20 rewards proportionally to stakers over time.

Users deposit a staking token, earn a separate reward token while their stake remains in the contract, and can withdraw or claim at any time. There is no mandatory lockup period in this design.

## Example

A reward period distributes 100 reward tokens over 100 seconds, or 1 token per second:

- Alice stakes 75 tokens.
- Bob stakes 25 tokens.
- After 100 seconds, Alice has earned 75 reward tokens and Bob has earned 25.

If Alice stakes alone for the first 50 seconds and Bob joins with an equal stake for the remaining 50 seconds, Alice earns 75 in total and Bob earns 25. A late joiner does not earn rewards from before joining.

## Features

- Separate staking and reward ERC-20 tokens
- Proportional, time-based reward distribution
- Flexible stake, withdraw, claim, and exit flows
- Owner-funded reward periods with a configurable amount and duration
- Active reward periods can be topped up without losing undistributed rewards
- Reward accounting uses a reward-per-token accumulator, avoiding loops over users
- Stake and reward funding record the amount actually received
- Recovery for unrelated ERC-20 tokens sent to the contract by mistake
- Custom errors and events
- OpenZeppelin Ownable, SafeERC20, and ReentrancyGuard

## How it works

1. Deploy StakingRewards with distinct staking-token and reward-token addresses and an initial owner.
2. Users approve the staking token and call stake.
3. The owner approves the reward token and calls notifyRewardAmount with a reward amount and duration in seconds.
4. Users call earned to view accrued rewards.
5. Users call claimReward to collect rewards, withdraw to recover part or all of their stake, or exit to collect both.

Rewards are updated before every stake, withdrawal, claim, and exit. This prevents a new deposit from earning rewards from before it arrived and preserves rewards earned before a withdrawal.

## Security considerations

- Only the owner can start or top up reward periods.
- The staking token and reward token cannot be the same contract.
- Accounting is updated before external token transfers where applicable.
- State-changing token flows use a reentrancy guard.
- The owner cannot use token recovery to withdraw the staking token or reward token.
- Invalid amounts, durations, and reward rates that round to zero are rejected.

## Assumptions and limitations

- This is a portfolio project and has not received an independent security audit.
- The owner is trusted to fund reward periods fairly and on time.
- Tokens are assumed to be standard, non-rebasing ERC-20 tokens.
- Fee-on-transfer deposits are recorded by actual amount received; transfer fees on withdrawals and claims are borne by the recipient.
- Reward periods should start after staking begins. Rewards allocated while nobody is staking are not distributed for that empty interval.
- Integer division can leave small reward dust in the contract.
- Reward accounting uses block timestamps, so it should not depend on second-level precision.

## Development

Install dependencies and run the test suite with Foundry:

    forge install
    forge fmt --check
    forge test -vv
    forge coverage --report summary

Current test status:

- 15 tests passing
- 96.70% line coverage for src/StakingRewards.sol
- 94.64% statement coverage for src/StakingRewards.sol
- Fuzz coverage for the rule that total earned rewards never exceed the funded reward budget

## Deployment

Copy .env.example to .env and set:

- STAKING_TOKEN_ADDRESS: the ERC-20 token users deposit
- REWARDS_TOKEN_ADDRESS: the ERC-20 token distributed as rewards
- INITIAL_OWNER: the account allowed to fund reward periods

Then run the deployment script with your chosen RPC endpoint and signer. Never commit a private key or a real .env file.

    forge script script/DeployStakingRewards.s.sol:DeployStakingRewards --rpc-url <RPC_URL> --broadcast

Use a local Anvil chain or a testnet before considering any mainnet deployment.

## License

MIT
