// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {StakingRewards} from "../src/StakingRewards.sol";

contract DeployStakingRewards is Script {
    function run() external returns (StakingRewards staking) {
        address stakingToken = vm.envAddress("STAKING_TOKEN_ADDRESS");
        address rewardsToken = vm.envAddress("REWARDS_TOKEN_ADDRESS");
        address initialOwner = vm.envOr("INITIAL_OWNER", msg.sender);

        vm.startBroadcast();
        staking = new StakingRewards(stakingToken, rewardsToken, initialOwner);
        vm.stopBroadcast();
    }
}
