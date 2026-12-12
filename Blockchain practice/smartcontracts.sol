// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract UserLedger {
    struct User {
        string name;
        uint256 balance;
        bool isRegistered;
    }

    uint256 public feeinBps = 100; //Comission in basis - 100 bps = 1%
    uint256 public maxTxLimit = 10 wei; //Maximum transaction limit


    bool private locked;
    //Points structure to a username
    mapping(string => User) private usersByName;
    //Connect wallet to a username
    mapping(address => string) private addressToUsername;
    string[] private userList;
    address private owner;
    address private pendingOwner;



    event UserRegistered(string name);
    event Deposit(string name, uint256 amount);
    event Transfer(string from, string to, uint256 amount, uint256 fee);
    event Withdraw(string name, uint256 amount);
    event OwnershipTransferStarted(address currentOwner, address nextOwner);
    event OwnershipTransferred(address oldOwner, address newOwner);

    //Check the owner, like decorator in Python
    modifier onlyOwner() {
        require(msg.sender == owner, "Caller is not the owner");
        _;  //Inserts the next code where it was executed
    }

    //Check if someone reentered the transaction
    modifier nonReentrant() {
        require(!locked, "Someone reentered!");
        locked = true;
        _;
        locked = false;
    }

    // Constructor
    constructor() {
        owner = msg.sender;
    }


    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Zero address is not allowed");
        pendingOwner = newOwner;
        emit OwnershipTransferStarted(owner, newOwner);
    }

    function acceptOwnership() external {
        require(msg.sender == pendingOwner, "Caller is not the owner");
        emit OwnershipTransferred(owner, pendingOwner);
        owner = pendingOwner;
        pendingOwner = address(0);  // Revert the invitation after setting a new owner
    }

    function setConfig(uint256 newFee, uint256 newLimit) external onlyOwner {
        require(newFee <= 1000, "Fee is 10% max");  //Check the comission
        require(newLimit > 0, "Limit should be positive!");  //Check the limit for being positive
        feeinBps = newFee;
        maxTxLimit = newLimit;
    }

    function registerUser(string calldata name) external {  // Calldata is used for only reading, we cannot rewrite it inside this fucntion
        require(!usersByName[name].isRegistered, "Username is already taken");
        require(bytes(addressToUsername[msg.sender]).length == 0, "Caller already registered"); 
        //If user is not registred, than the length is bytes in memory will be zero
        //(there is no other way to check the existance of a user without creating a new mapping)

        usersByName[name] = User({
            name: name,
            balance: 0,
            isRegistered: true
        });
        addressToUsername[msg.sender] = name;
        userList.push(name);

        emit UserRegistered(name);
    }

    function deposit() external payable {
        string memory name = addressToUsername[msg.sender]; //Temporary copy from storage(the variable itself doesn't change if memory variable changes)
        require(bytes(name).length > 0, " User is not registered");
        require(msg.value > 0, "Deposit must be greater than 0!");

        usersByName[name].balance += msg.value;
        emit Deposit(name, msg.value);
    }

    function transfer(string calldata receiverName, uint256 amount) external {
        string memory senderName = addressToUsername[msg.sender];
        require(bytes(senderName).length > 0, "Sender is not registered");
        require(usersByName[receiverName].isRegistered, "Receiver does not exist( Choose another one");
        require(keccak256(bytes(senderName)) != keccak256(bytes(receiverName)), "Cannot transfer to yourself");
        //Solidity does not support direct string comparison, so we crypt(keccak256) the bytes of a usernames and only then compare
        require(amount > 0 && amount <= maxTxLimit, "Amount is not in (0, maxTxLimit]! Less than 0 or bigger that max Transaction limit");

        uint256 fee = (amount * feeinBps) / 10000;
        uint256 totalAmount = amount + fee;

        require(usersByName[senderName].balance >= totalAmount, "Balance is less than the sending amount + fees for the transaction");

        usersByName[senderName].balance -= totalAmount;
        usersByName[receiverName].balance += amount;

        string memory ownerName = addressToUsername[owner];
        if (bytes(ownerName).length > 0) {
            usersByName[ownerName].balance += fee;
        }

        emit Transfer(senderName, receiverName, amount, fee);
    }

    function withdraw(uint256 amount) external nonReentrant {
        string memory name = addressToUsername[msg.sender];
        require(bytes(name).length > 0, "User is not registered");
        require(amount > 0, "Withdraw amount should be positive");
        require(usersByName[name].balance >= amount, "Not enough money to proceed");

        usersByName[name].balance -= amount;


        //payable gives chance to transfer money, ("") means that receiver user just receives money
        (bool ok, ) = payable(msg.sender).call{value: amount}(""); //We catch errors here like in Go
        require(ok, "ETH transfer failed(");

        emit Withdraw(name, amount);
    }

    //Simple getter for balance
    function getBalance(string calldata name) external view returns (uint256) {
        require(usersByName[name].isRegistered, "User is not registered");
        return usersByName[name].balance;
    }

}

contract MaliciousAndRejectTester {
    UserLedger public target;
    bool public rejectMode;
    uint256 public attackCount;

    constructor(address _target) {
        target = UserLedger(_target);
    }

    function setRejectMode(bool _reject) external {
        rejectMode = _reject;
    }

    function registerAndDeposit(string calldata name) external payable {
        target.registerUser(name);
        target.deposit{value: msg.value}();
    }

    function attackWithdraw(uint256 amount) external {
        attackCount = 0;
        target.withdraw(amount);
    }

    receive() external payable {
        if (rejectMode) {
            revert("SC06 Test: I refuse incoming ETH!");
        }
        if (attackCount < 2 && address(target).balance >= msg.value) {
            attackCount++;
            target.withdraw(msg.value);
        }
    }
}