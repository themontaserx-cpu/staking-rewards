// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {StakingRewards} from "../src/StakingRewards.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract StakingRewardsTest is Test {
    uint256 internal constant START = 1_700_000_000;

    MockERC20 internal stakingToken;
    MockERC20 internal rewardsToken;
    StakingRewards internal staking;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal attacker = makeAddr("attacker");

    function setUp() public {
        vm.warp(START);

        stakingToken = new MockERC20("Staking Token", "STK");
        rewardsToken = new MockERC20("Reward Token", "RWD");
        staking = new StakingRewards(address(stakingToken), address(rewardsToken), owner);

        stakingToken.mint(alice, 1_000 ether);
        stakingToken.mint(bob, 1_000 ether);
        rewardsToken.mint(owner, 10_000 ether);

        vm.prank(alice);
        stakingToken.approve(address(staking), type(uint256).max);
        vm.prank(bob);
        stakingToken.approve(address(staking), type(uint256).max);
        vm.prank(owner);
        rewardsToken.approve(address(staking), type(uint256).max);
    }

    function _stake(address user, uint256 amount) internal {
        vm.prank(user);
        staking.stake(amount);
    }

    function _startRewards(uint256 amount, uint256 duration) internal {
        vm.prank(owner);
        staking.notifyRewardAmount(amount, duration);
    }

    function test_StakeTransfersTokensAndRecordsBalance() public {
        _stake(alice, 40 ether);

        assertEq(stakingToken.balanceOf(alice), 960 ether);
        assertEq(stakingToken.balanceOf(address(staking)), 40 ether);
        assertEq(staking.stakedBalance(alice), 40 ether);
        assertEq(staking.totalStaked(), 40 ether);
    }

    function test_RewardsAreProportionalToStake() public {
        _stake(alice, 75 ether);
        _stake(bob, 25 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 100);

        assertEq(staking.earned(alice), 75 ether);
        assertEq(staking.earned(bob), 25 ether);
    }

    function test_LateJoinerDoesNotEarnFromBeforeJoining() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 50);
        _stake(bob, 100 ether);

        vm.warp(START + 100);

        assertEq(staking.earned(alice), 75 ether);
        assertEq(staking.earned(bob), 25 ether);
    }

    function test_ClaimRewardDoesNotPayTwice() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 50);
        vm.prank(alice);
        uint256 firstClaim = staking.claimReward();

        assertEq(firstClaim, 50 ether);
        assertEq(rewardsToken.balanceOf(alice), 50 ether);
        assertEq(staking.earned(alice), 0);

        vm.warp(START + 100);
        assertEq(staking.earned(alice), 50 ether);

        vm.prank(alice);
        uint256 secondClaim = staking.claimReward();
        assertEq(secondClaim, 50 ether);
        assertEq(rewardsToken.balanceOf(alice), 100 ether);
    }

    function test_WithdrawKeepsAlreadyEarnedRewards() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 50);
        vm.prank(alice);
        staking.withdraw(100 ether);

        vm.warp(START + 100);
        assertEq(staking.earned(alice), 50 ether);

        vm.prank(alice);
        staking.claimReward();
        assertEq(rewardsToken.balanceOf(alice), 50 ether);
        assertEq(stakingToken.balanceOf(alice), 1_000 ether);
    }

    function test_ExitReturnsStakeAndRewards() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 100);
        vm.prank(alice);
        (uint256 stakeAmount, uint256 rewardAmount) = staking.exit();

        assertEq(stakeAmount, 100 ether);
        assertEq(rewardAmount, 100 ether);
        assertEq(stakingToken.balanceOf(alice), 1_000 ether);
        assertEq(rewardsToken.balanceOf(alice), 100 ether);
        assertEq(staking.totalStaked(), 0);
    }

    function test_RewardsStopAfterPeriodEnds() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 1_000);

        assertEq(staking.earned(alice), 100 ether);
    }

    function test_ConstructorRejectsZeroAndSameToken() public {
        vm.expectRevert(StakingRewards.ZeroAddress.selector);
        new StakingRewards(address(0), address(rewardsToken), owner);

        vm.expectRevert(StakingRewards.ZeroAddress.selector);
        new StakingRewards(address(stakingToken), address(0), owner);

        vm.expectRevert(StakingRewards.SameToken.selector);
        new StakingRewards(address(stakingToken), address(stakingToken), owner);
    }

    function test_StakeAndWithdrawRejectInvalidAmounts() public {
        vm.prank(alice);
        vm.expectRevert(StakingRewards.ZeroAmount.selector);
        staking.stake(0);

        _stake(alice, 10 ether);

        vm.prank(alice);
        vm.expectRevert(StakingRewards.ZeroAmount.selector);
        staking.withdraw(0);

        vm.prank(alice);
        vm.expectRevert(StakingRewards.InsufficientStake.selector);
        staking.withdraw(11 ether);
    }

    function test_ClaimAndExitRejectWhenNothingIsAvailable() public {
        vm.prank(alice);
        vm.expectRevert(StakingRewards.NoRewards.selector);
        staking.claimReward();

        vm.prank(alice);
        vm.expectRevert(StakingRewards.ZeroAmount.selector);
        staking.exit();
    }

    function test_OnlyOwnerCanStartRewardsOrRecoverTokens() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, attacker));
        staking.notifyRewardAmount(100 ether, 100);

        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, attacker));
        staking.recoverERC20(address(stakingToken), 1 ether);
    }

    function test_NotifyRewardAmountRejectsInvalidInputs() public {
        vm.startPrank(owner);

        vm.expectRevert(StakingRewards.ZeroAmount.selector);
        staking.notifyRewardAmount(0, 100);

        vm.expectRevert(StakingRewards.InvalidDuration.selector);
        staking.notifyRewardAmount(100 ether, 0);

        vm.expectRevert(StakingRewards.RewardRateTooLow.selector);
        staking.notifyRewardAmount(1, 100);

        vm.stopPrank();
    }

    function test_ToppingUpActivePeriodKeepsLeftoverRewards() public {
        _stake(alice, 100 ether);
        _startRewards(100 ether, 100);

        vm.warp(START + 50);
        _startRewards(100 ether, 100);

        assertEq(staking.rewardRate(), 1.5 ether);
        assertEq(staking.periodFinish(), START + 150);

        vm.warp(START + 150);
        assertEq(staking.earned(alice), 200 ether);
    }

    function test_RecoverUnrelatedTokenButProtectStakingAndRewards() public {
        MockERC20 unrelated = new MockERC20("Unrelated", "UNR");
        unrelated.mint(address(staking), 10 ether);
        stakingToken.mint(address(staking), 10 ether);
        rewardsToken.mint(address(staking), 10 ether);

        vm.startPrank(owner);

        staking.recoverERC20(address(unrelated), 10 ether);
        assertEq(unrelated.balanceOf(owner), 10 ether);

        vm.expectRevert(StakingRewards.ProtectedToken.selector);
        staking.recoverERC20(address(stakingToken), 1 ether);

        vm.expectRevert(StakingRewards.ProtectedToken.selector);
        staking.recoverERC20(address(rewardsToken), 1 ether);

        vm.stopPrank();
    }

    function testFuzz_TotalEarnedNeverExceedsRewardBudget(uint256 aliceStake, uint256 bobStake, uint256 elapsed)
        public
    {
        aliceStake = bound(aliceStake, 1 ether, 1_000 ether);
        bobStake = bound(bobStake, 1 ether, 1_000 ether);
        elapsed = bound(elapsed, 0, 200);

        _stake(alice, aliceStake);
        _stake(bob, bobStake);
        _startRewards(100 ether, 100);

        vm.warp(START + elapsed);

        uint256 totalEarned = staking.earned(alice) + staking.earned(bob);
        assertLe(totalEarned, 100 ether);
        assertEq(staking.totalStaked(), aliceStake + bobStake);
    }
}
