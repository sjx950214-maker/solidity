// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract NftAuctionProxy {
    // 逻辑合约地址
    address public implementation;
    
    // 管理员地址
    address public admin;
    
    // 确保只有管理员能调用
    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }
    
    // 构造函数
    constructor(address _implementation) {
        admin = msg.sender;
        implementation = _implementation;
    }
    
    // 升级逻辑合约
    function upgradeTo(address _newImplementation) public onlyAdmin {
        implementation = _newImplementation;
    }
    
    // 修改管理员
    function changeAdmin(address _newAdmin) public onlyAdmin {
        require(_newAdmin != address(0), "Invalid address");
        admin = _newAdmin;
    }
    
    /**
     * Fallback 函数 - 核心魔法！
     * 当调用的函数不存在于本合约时，会执行此函数
     * 通过 delegatecall 调用逻辑合约的代码
     */
    fallback() external payable {
        address _impl = implementation;
        require(_impl != address(0), "Implementation not set");
        
        assembly {
            // 复制calldata
            calldatacopy(0, 0, calldatasize())
            
            // delegatecall
            let result := delegatecall(gas(), _impl, 0, calldatasize(), 0, 0)
            
            // 复制返回数据
            returndatacopy(0, 0, returndatasize())
            
            // 根据结果返回
            switch result
            case 0 {
                revert(0, returndatasize())
            }
            default {
                return(0, returndatasize())
            }
        }
    }
    
    // 接收ETH
    receive() external payable {}
}