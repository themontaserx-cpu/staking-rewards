// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract StakingRewards is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant PRECISION = 1e18;

    IERC20 public immutable stakingToken;
    IERC20 public immutable rewardsToken;

    uint256 public totalStaked;
    uint256 public rewardRate;
    uint256 public periodFinish;
    uint256 public lastUpdateTime;
    uint256 public rewardPerTokenStored;

    mapping(address => uint256) public stakedBalance;
    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    error ZeroAddress();
    error SameToken();
    error ZeroAmount();
    error InsufficientStake();
    error NoRewards();
    error InvalidDuration();
    error RewardRateTooLow();
    error InsufficientRewardBalance();
    error ProtectedToken();

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardPeriodStarted(uint256 amount, uint256 duration, uint256 rewardRate, uint256 periodFinish);
    event TokenRecovered(address indexed token, uint256 amount);

    constructor(address stakingToken_, address rewardsToken_, address initialOwner) Ownable(initialOwner) {
        if (stakingToken_ == address(0) || rewardsToken_ == address(0)) revert ZeroAddress();
        if (stakingToken_ == rewardsToken_) revert SameToken();

        stakingToken = IERC20(stakingToken_);
        rewardsToken = IERC20(rewardsToken_);
    }

    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) return rewardPerTokenStored;

        uint256 elapsed = lastTimeRewardApplicable() - lastUpdateTime;
        return rewardPerTokenStored + (elapsed * rewardRate * PRECISION) / totalStaked;
    }

    function earned(address account) public view returns (uint256) {
        uint256 unpaidPerToken = rewardPerToken() - userRewardPerTokenPaid[account];
        return (stakedBalance[account] * unpaidPerToken) / PRECISION + rewards[account];
    }

    function _updateReward(address account) internal {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();

        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
    }

    function stake(uint256 amount) external nonReentrant returns (uint256 received) {
        if (amount == 0) revert ZeroAmount();

        _updateReward(msg.sender);

        uint256 balanceBefore = stakingToken.balanceOf(address(this));
        stakingToken.safeTransferFrom(msg.sender, address(this), amount);
        received = stakingToken.balanceOf(address(this)) - balanceBefore;
        if (received == 0) revert ZeroAmount();

        stakedBalance[msg.sender] += received;
        totalStaked += received;

        emit Staked(msg.sender, received);
    }

    function withdraw(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();

        _updateReward(msg.sender);
        _withdraw(msg.sender, amount);
    }

    function claimReward() external nonReentrant returns (uint256 amount) {
        _updateReward(msg.sender);
        amount = _claimReward(msg.sender);
    }

    function exit() external nonReentrant returns (uint256 stakeAmount, uint256 rewardAmount) {
        _updateReward(msg.sender);

        stakeAmount = stakedBalance[msg.sender];
        rewardAmount = rewards[msg.sender];
        if (stakeAmount == 0 && rewardAmount == 0) revert ZeroAmount();

        if (stakeAmount > 0) {
            stakedBalance[msg.sender] = 0;
            totalStaked -= stakeAmount;
        }
        if (rewardAmount > 0) {
            rewards[msg.sender] = 0;
        }

        if (stakeAmount > 0) {
            stakingToken.safeTransfer(msg.sender, stakeAmount);
            emit Withdrawn(msg.sender, stakeAmount);
        }
        if (rewardAmount > 0) {
            rewardsToken.safeTransfer(msg.sender, rewardAmount);
            emit RewardClaimed(msg.sender, rewardAmount);
        }
    }

    function _withdraw(address account, uint256 amount) internal {
        if (amount > stakedBalance[account]) revert InsufficientStake();

        stakedBalance[account] -= amount;
        totalStaked -= amount;

        stakingToken.safeTransfer(account, amount);
        emit Withdrawn(account, amount);
    }

    function _claimReward(address account) internal returns (uint256 amount) {
        amount = rewards[account];
        if (amount == 0) revert NoRewards();

        rewards[account] = 0;
        rewardsToken.safeTransfer(account, amount);
        emit RewardClaimed(account, amount);
    }

    function notifyRewardAmount(uint256 amount, uint256 duration)
        external
        nonReentrant
        onlyOwner
        returns (uint256 received, uint256 newRewardRate)
    {
        if (amount == 0) revert ZeroAmount();
        if (duration == 0) revert InvalidDuration();

        _updateReward(address(0));

        uint256 leftover = 0;
        if (periodFinish > block.timestamp) {
            leftover = (periodFinish - block.timestamp) * rewardRate;
        }

        uint256 balanceBefore = rewardsToken.balanceOf(address(this));
        rewardsToken.safeTransferFrom(msg.sender, address(this), amount);
        received = rewardsToken.balanceOf(address(this)) - balanceBefore;
        if (received == 0) revert ZeroAmount();

        newRewardRate = (received + leftover) / duration;
        if (newRewardRate == 0) revert RewardRateTooLow();
        if (newRewardRate > rewardsToken.balanceOf(address(this)) / duration) {
            revert InsufficientRewardBalance();
        }

        rewardRate = newRewardRate;
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + duration;

        emit RewardPeriodStarted(received, duration, newRewardRate, periodFinish);
    }

    function recoverERC20(address token, uint256 amount) external nonReentrant onlyOwner {
        if (token == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (token == address(stakingToken) || token == address(rewardsToken)) {
            revert ProtectedToken();
        }

        IERC20(token).safeTransfer(owner(), amount);
        emit TokenRecovered(token, amount);
    }
}
