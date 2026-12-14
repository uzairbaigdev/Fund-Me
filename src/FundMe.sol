// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title FundMe
/// @notice Collects ETH contributions above a minimum and lets the owner withdraw them.
contract FundMe {
    /// @notice Smallest accepted contribution.
    uint256 public constant minimumFund = 0.01 ether;

    /// @notice Account allowed to withdraw contributed funds.
    address public immutable owner;

    /// @notice Contributions still available for the owner to withdraw.
    uint256 public totalFunds;

    /// @notice Historical total contributed by each address.
    mapping(address contributor => uint256 amount) public contributions;

    /// @dev Prevents a withdrawal callback from starting another withdrawal.
    bool private withdrawalLocked;

    event Funded(address indexed contributor, uint256 amount);
    event Withdrawn(address indexed owner, uint256 amount);

    error NotOwner();
    error ContributionTooSmall(uint256 sent, uint256 minimum);
    error WithdrawalInProgress();
    error WithdrawalFailed();

    constructor() {
        owner = msg.sender;
    }

    function fund() external payable {
        if (msg.value < minimumFund) {
            revert ContributionTooSmall(msg.value, minimumFund);
        }

        contributions[msg.sender] += msg.value;
        totalFunds += msg.value;

        emit Funded(msg.sender, msg.value);
    }

    function getContribution(address contributor) external view returns (uint256) {
        return contributions[contributor];
    }

    /// @notice Returns the contract's actual ETH balance, including any forced ETH.
    function getContractBalance() external view returns (uint256) {
        return address(this).balance;
    }

    function withdraw() external {
        if (msg.sender != owner) revert NotOwner();
        if (withdrawalLocked) revert WithdrawalInProgress();

        withdrawalLocked = true;

        uint256 amount = totalFunds;
        totalFunds = 0;

        emit Withdrawn(owner, amount);

        (bool success,) = payable(owner).call{value: amount}("");
        if (!success) revert WithdrawalFailed();

        withdrawalLocked = false;
    }
}
