// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";

contract NftAuction {
    enum AuctionStatus { Active, Ended, Cancelled } //激活、结束、取消
    enum BidStatus { Placed, Withdrawn, Invalid} //已出价、已撤销
    enum AuthorizationStatus { Authorized, Revoked } //授权、撤销授权
    enum AuctionResult { NoBids, Sold, Unsold } //无出价、已售出、未售出
    enum WithdrawStatus { NotWithdrawn, Withdrawn } //未提取、已提取
    enum ClaimStatus { NotClaimed, Claimed } //未领取、已领取
    enum RefundStatus { NotRefunded, Refunded } //未退款、已退款
    enum CancelStatus { NotCancelled, Cancelled } //未取消、已取消

    //定义拍卖结构体
    struct Auction {
        uint256 tokenId; //拍卖的NFT的tokenId
        uint256 startPrice; //起拍价
        uint256 highestBid; //当前最高出价
        uint256 endTime; //拍卖结束时间
        address tokenAddress; //NFT合约地址
        address seller; //卖家地址
        address highestBidder; //当前最高出价者
        AuctionStatus ended; //拍卖状态
        AuctionResult result; //拍卖结果
        ClaimStatus claimStatus; //领取状态
        WithdrawStatus withdrawStatus; //提取状态
    }

    //定义出价结构体
    struct Bid {
        uint256 auctionId; //拍卖ID
        uint256 amount; //出价金额
        address bidder; //出价者地址
        BidStatus status; //出价状态
        RefundStatus refundStatus; //退款状态
    }
    //定义授权结构体
    struct Authorization {
        address tokenAddress; //NFT合约地址
        AuthorizationStatus authorized; //是否授权
    }

    //定义拍卖列表
    mapping(uint256 => Auction) public auctions;
    //定义出价列表 mapping(uint256 => Bid[]) public bids; //每个拍卖ID对应一个出价列表
    mapping(uint256 => mapping(address => Bid)) public bids;
    //定义授权列表
    mapping(address => mapping(address => Authorization)) public authorizedSellers; //卖家地址 => NFT合约地址 => 授权信息

    //定义拍卖费用比例（例如：5%）
    uint256 public auctionFeePercent = 5;
    //定义拍卖ID计数器
    uint256 public auctionIdCounter;
    //定义NFT的tokenId计数器
    uint256 public tokenIdCounter = 0;
    //定义拍卖持续时间
    uint256 public auctionDuration = 3 days;
    //定义合约创始人
    address public founder;
    // //定义手续费收取地址
    address public feeRecipient;


    event AuthorizeSeller(address indexed seller, address indexed tokenAddress);
    event RevokeSellerAuthorization(address indexed seller, address indexed tokenAddress);
    event CreateAuction(address indexed tokenAddress,address indexed seller, uint256 indexed auctionId, uint256 tokenId, uint256 startPrice, uint256 endTime);
    event CancelAuction(uint256 indexed auctionId);
    event PlaceBid(uint256 indexed auctionId, address indexed bidder, uint256 amount);
    event EndAuction(uint256 indexed auctionId);

    function initialize(address _feeRecipient, address _founder) external {
        require(founder == address(0), "Contract already initialized");
        require(_feeRecipient != address(0), "Invalid fee recipient address");
        founder = _founder;
        feeRecipient = _feeRecipient;
    }

    modifier onlyAuthorizedSeller(address _tokenAddress) {
        require(authorizedSellers[msg.sender][_tokenAddress].authorized == AuthorizationStatus.Authorized, "Not authorized to sell this token");
        _;
    }

    //授权拍卖
    function authorizeSeller(address _tokenAddress,uint256 _tokenId) external returns (bool) {
        require(_tokenAddress != address(0), "Invalid token address");
        //验证卖家是否为NFT的拥有者

        IERC721 tokenContract = IERC721(_tokenAddress);
        require(tokenContract.ownerOf(_tokenId) == msg.sender,"Only the owner of the token can authorize it for auction");
        authorizedSellers[msg.sender][_tokenAddress] = Authorization({
            tokenAddress: _tokenAddress,
            authorized: AuthorizationStatus.Authorized
        });
        emit AuthorizeSeller(msg.sender, _tokenAddress);
        return true;
    }

    //取消授权
    function revokeSellerAuthorization(address _tokenAddress) external onlyAuthorizedSeller(_tokenAddress)  returns (bool)  {
        require(_tokenAddress != address(0), "Invalid token address");
        authorizedSellers[msg.sender][_tokenAddress] = Authorization({
            tokenAddress: _tokenAddress,
            authorized: AuthorizationStatus.Revoked
        });
        emit RevokeSellerAuthorization(msg.sender, _tokenAddress);
        return true;
    }

    //上架拍卖
    function createAuction(address _tokenAddress,uint256 _startPrice,uint256 _auctionDuration,uint256 _tokenId) external onlyAuthorizedSeller(_tokenAddress) returns (bool) {
        require(_startPrice > 0, "Start price must be greater than zero");
        require(authorizedSellers[msg.sender][_tokenAddress].authorized == AuthorizationStatus.Authorized, "Not authorized to sell this token");

        auctions[auctionIdCounter] = Auction({
            tokenId: _tokenId,
            startPrice: _startPrice,
            highestBid: 0,
            endTime: block.timestamp + _auctionDuration,
            tokenAddress: _tokenAddress,
            seller: msg.sender,
            highestBidder: address(0),
            ended: AuctionStatus.Active,
            result: AuctionResult.NoBids,
            claimStatus: ClaimStatus.NotClaimed,
            withdrawStatus: WithdrawStatus.NotWithdrawn
        });
        auctionIdCounter++;
        tokenIdCounter++;
        emit CreateAuction(_tokenAddress,msg.sender, auctionIdCounter, _tokenId, _startPrice, block.timestamp + _auctionDuration);
        return true;
    }

    //下架拍卖
    function cancelAuction(uint256 _auctionId) external returns (bool) {
        Auction storage auction = auctions[_auctionId];
        require(auction.tokenId != 0, "Auction does not exist");
        require(auction.seller == msg.sender, "Only the seller can cancel the auction");
        require(auction.ended == AuctionStatus.Active, "Auction is not active");
        require(authorizedSellers[msg.sender][auction.tokenAddress].authorized == AuthorizationStatus.Authorized, "Not authorized to sell this token");

        auction.ended = AuctionStatus.Cancelled;
        //如果有出价，退款给出价者
        if (auction.highestBidder != address(0)) {
            Bid storage previousBid = bids[_auctionId][auction.highestBidder];
            //将出价设置成无效，并标记为已退款
            previousBid.status = BidStatus.Invalid;
            previousBid.refundStatus = RefundStatus.Refunded;
            //退款给之前的最高出价者
            (bool success, ) = auction.highestBidder.call{value: auction.highestBid}("");
            require(success, "Refund failed");
        }

        emit CancelAuction(_auctionId);
        return true;
    }
    
    // 出价
    function placeBid(uint256 _auctionId) external payable returns (bool) {
        require(msg.value > 0, "Invalid seller amount");

        Auction storage auction = auctions[_auctionId];
        require(auction.tokenId != 0, "Auction does not exist");
        //拍卖状态必须是激活状态
        require(auction.ended == AuctionStatus.Active, "Auction is not active");
        //拍卖时间必须未结束
        require(block.timestamp < auction.endTime, "Auction has ended");
        //拍卖额度必须高于起拍价和当前最高出价
        require(msg.value > auction.startPrice && msg.value > auction.highestBid, "Bid must be higher than current highest bid and start price");

        //如果有之前的最高出价，退还给之前的最高出价者
        if (auction.highestBidder != address(0)) {
            Bid storage previousBid = bids[_auctionId][auction.highestBidder];
            //将出价设置成无效，并标记为已退款
            previousBid.status = BidStatus.Invalid;
            previousBid.refundStatus = RefundStatus.Refunded;
            //退款给之前的最高出价者
            (bool success, ) = auction.highestBidder.call{value: auction.highestBid}("");
            require(success, "Refund failed");
        }

        //记录新的最高出价
        auction.highestBid = msg.value;
        auction.highestBidder = msg.sender;
        //更新出价记录
        bids[_auctionId][msg.sender] = Bid({
            auctionId: _auctionId,
            amount: msg.value,
            bidder: msg.sender,
            status: BidStatus.Placed,
            refundStatus: RefundStatus.NotRefunded
        });

        emit PlaceBid(_auctionId, msg.sender, msg.value);
        return true;
    }

    //结束拍卖
    function endAuction(uint256 _auctionId) external returns (bool) {
        //定义拍卖结构体
        Auction storage auction = auctions[_auctionId];
        require(auction.tokenId != 0, "Auction does not exist");
        require(auction.seller == msg.sender, "Only the seller can end the auction");
        require(auction.ended == AuctionStatus.Active, "Auction is not active");
        require(block.timestamp >= auction.endTime, "Auction has not ended yet");

        auction.ended = AuctionStatus.Ended;
        if (auction.highestBidder != address(0)) {
            //将状态改为物品已卖出
            auction.result = AuctionResult.Sold;
            //将NFT改为已提取
            auction.claimStatus = ClaimStatus.Claimed;
            //将状态改为已提现
            auction.withdrawStatus = WithdrawStatus.Withdrawn;

            //将NFT转移给最高出价者
            IERC721 tokenContract = IERC721(auction.tokenAddress);
            tokenContract.safeTransferFrom(auction.seller, auction.highestBidder, auction.tokenId);
            //将拍卖款项转移给卖家，扣除手续费
            uint256 feeAmount = (auction.highestBid * auctionFeePercent) / 100;
            uint256 sellerAmount = auction.highestBid - feeAmount;
            
            //查询版税
            (address royaltyReceiver, uint256 royaltyAmount) = getRoyaltyInfo(auction.tokenAddress, auction.tokenId);
            if (royaltyAmount > 0 && royaltyReceiver != address(0)) {
                //如果有版税，先支付版税
                (bool successRoyalty, ) = royaltyReceiver.call{value: royaltyAmount}("");
                require(successRoyalty, "Payment of royalty failed");
                //从卖家金额中扣除版税
                sellerAmount -= royaltyAmount;
            }

            //将款项转移给卖家和手续费收取地址
            (bool successSeller, ) = auction.seller.call{value: sellerAmount}("");
            require(successSeller, "Payment to seller failed");
            //将手续费转移给手续费收取地址
            (bool successFee, ) = feeRecipient.call{value: feeAmount}("");
            require(successFee, "Payment of fee failed");
        } else {
            //超过结束时间但没有出价，状态改为未售出
            require(msg.sender == founder || msg.sender == auction.seller, "There should be no highest bidder if there are no bids");
            auction.result = AuctionResult.Unsold;
        }
        emit EndAuction(_auctionId);
        return true;
    }

    //查询拍卖详情
    function getAuctionDetails(uint256 _auctionId) external view returns (Auction memory) {
        require(auctions[_auctionId].tokenId != 0, "Auction does not exist");
        return auctions[_auctionId];
    }

    //查询出价详情
    function getBidDetails(uint256 _auctionId, address _bidder) external view returns(Bid memory) {
        require(auctions[_auctionId].tokenId != 0, "Auction does not exist");
        return bids[_auctionId][_bidder];
    }

    //查询授权详情
    function getAuthorizationDetails(address _seller, address _tokenAddress) external view returns(Authorization memory) {
            return authorizedSellers[_seller][_tokenAddress];
    }

    //查询版税
    function getRoyaltyInfo(address _tokenAddress, uint256 _tokenId) internal view returns (address receiver, uint256 royaltyAmount) {
        IERC721 tokenContract = IERC721(_tokenAddress);
        if (tokenContract.supportsInterface(type(IERC2981).interfaceId)) {
            (receiver, royaltyAmount) = IERC2981(_tokenAddress).royaltyInfo(_tokenId, 10000); // 10000表示100%
        } else {
            receiver = address(0);
            royaltyAmount = 0;
        }
    }
}