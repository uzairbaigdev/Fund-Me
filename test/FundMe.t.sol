// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {FundMe} from "../src/FundMe.sol";

contract FundMeTest is Test {
    event Funded(address indexed contributor, uint256 amount);
    event Withdrawn(address indexed owner, uint256 amount);

    FundMe private fundMe;
    address private owner;
    address private alice;
    address private bob;

    function setUp() public {
        owner = makeAddr("owner");
        alice = makeAddr("alice");
        bob = makeAddr("bob");

        vm.prank(owner);
        fundMe = new FundMe();
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function test_ConstructorSetsOwnerAndMinimum() public view {
        assertEq(fundMe.owner(), owner);
        assertEq(fundMe.minimumFund(), 0.01 ether);
    }

    function test_FundUpdatesContributionTotalAndBalance() public {
        vm.prank(alice);
        fundMe.fund{value: 1 ether}();

        assertEq(fundMe.getContribution(alice), 1 ether);
        assertEq(fundMe.totalFunds(), 1 ether);
        assertEq(fundMe.getContractBalance(), 1 ether);
    }

    function test_GetContractBalanceIncludesUnaccountedEth() public {
        vm.deal(address(fundMe), 1 ether);

        assertEq(fundMe.getContractBalance(), 1 ether);
        assertEq(fundMe.totalFunds(), 0);
    }

    function test_FundAccumulatesRepeatedContributions() public {
        vm.startPrank(alice);
        fundMe.fund{value: 0.01 ether}();
        fundMe.fund{value: 0.5 ether}();
        vm.stopPrank();

        assertEq(fundMe.getContribution(alice), 0.51 ether);
        assertEq(fundMe.totalFunds(), 0.51 ether);
    }

    function test_TracksContributionsSeparatelyByAddress() public {
        vm.prank(alice);
        fundMe.fund{value: 0.2 ether}();
        vm.prank(bob);
        fundMe.fund{value: 0.4 ether}();

        assertEq(fundMe.contributions(alice), 0.2 ether);
        assertEq(fundMe.getContribution(alice), 0.2 ether);
        assertEq(fundMe.contributions(bob), 0.4 ether);
        assertEq(fundMe.getContribution(bob), 0.4 ether);
        assertEq(fundMe.totalFunds(), 0.6 ether);
    }

    function test_FundEmitsFundedEvent() public {
        vm.expectEmit(true, false, false, true);
        emit Funded(alice, 0.1 ether);

        vm.prank(alice);
        fundMe.fund{value: 0.1 ether}();
    }

    function test_RevertWhenContributionIsBelowMinimum() public {
        vm.expectRevert(abi.encodeWithSelector(FundMe.ContributionTooSmall.selector, 0.01 ether - 1, 0.01 ether));
        vm.prank(alice);
        fundMe.fund{value: 0.01 ether - 1}();
    }

    function test_RevertWhenContributionIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(FundMe.ContributionTooSmall.selector, 0, 0.01 ether));
        vm.prank(alice);
        fundMe.fund();
    }

    function testFuzz_FundAtOrAboveMinimum(uint96 amount) public {
        amount = uint96(bound(amount, 0.01 ether, 10 ether));
        vm.deal(alice, amount);

        vm.prank(alice);
        fundMe.fund{value: amount}();

        assertEq(fundMe.getContribution(alice), amount);
        assertEq(fundMe.totalFunds(), amount);
    }

    function test_WithdrawReturnsFundsAndResetsTotal() public {
        vm.prank(alice);
        fundMe.fund{value: 1 ether}();
        uint256 ownerBalanceBefore = owner.balance;

        vm.prank(owner);
        fundMe.withdraw();

        assertEq(owner.balance, ownerBalanceBefore + 1 ether);
        assertEq(fundMe.totalFunds(), 0);
        assertEq(fundMe.getContractBalance(), 0);
        assertEq(fundMe.getContribution(alice), 1 ether);
    }

    function test_WithdrawEmitsWithdrawnEvent() public {
        vm.prank(alice);
        fundMe.fund{value: 1 ether}();

        vm.expectEmit(true, false, false, true);
        emit Withdrawn(owner, 1 ether);
        vm.prank(owner);
        fundMe.withdraw();
    }

    function test_RevertWhenNonOwnerWithdraws() public {
        vm.expectRevert(FundMe.NotOwner.selector);
        vm.prank(alice);
        fundMe.withdraw();
    }

    function test_WithdrawWithNoFundsSucceeds() public {
        vm.prank(owner);
        fundMe.withdraw();

        assertEq(fundMe.totalFunds(), 0);
    }

    function test_RevertWhenOwnerRejectsWithdrawal() public {
        RejectingOwner rejectingOwner = new RejectingOwner();
        FundMe rejectingFund = rejectingOwner.deployFundMe();
        vm.deal(alice, 10 ether);
        vm.prank(alice);
        rejectingFund.fund{value: 0.1 ether}();

        vm.expectRevert(FundMe.WithdrawalFailed.selector);
        rejectingOwner.withdraw(rejectingFund);
        assertEq(rejectingFund.totalFunds(), 0.1 ether);
    }

    function test_ReentrantOwnerCannotWithdrawTwice() public {
        ReentrantOwner reentrantOwner = new ReentrantOwner();
        FundMe reentrantFund = reentrantOwner.deployFundMe();
        vm.deal(alice, 10 ether);
        vm.prank(alice);
        reentrantFund.fund{value: 1 ether}();

        reentrantOwner.withdraw(reentrantFund);

        assertTrue(reentrantOwner.reentryWasBlocked());
        assertEq(reentrantFund.totalFunds(), 0);
        assertEq(address(reentrantFund).balance, 0);
        assertEq(address(reentrantOwner).balance, 1 ether);
    }
}

contract RejectingOwner {
    function deployFundMe() external returns (FundMe) {
        return new FundMe();
    }

    function withdraw(FundMe fundMe) external {
        fundMe.withdraw();
    }

    receive() external payable {
        revert("no ETH");
    }
}

contract ReentrantOwner {
    bool public reentryWasBlocked;

    function deployFundMe() external returns (FundMe) {
        return new FundMe();
    }

    function withdraw(FundMe fundMe) external {
        fundMe.withdraw();
    }

    receive() external payable {
        (bool success,) = msg.sender.call(abi.encodeCall(FundMe.withdraw, ()));
        reentryWasBlocked = !success;
    }
}
