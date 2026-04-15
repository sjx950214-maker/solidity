import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

export default buildModule("NftAuctionModule", (m) => {
    // 部署NftAuction合约
    const NftAuction = m.contract("NftAuction");
    const feeRecipient = "0x4665106E05178FDf9ffE14C260232b6dF2165D4D"; // 替换为实际的手续费接收地址
    const founder = "0x4665106E05178FDf9ffE14C260232b6dF2165D4D"; // 替换为实际的创始人地址
    
    // 部署代理合约
    const NftAuctionProxy = m.contract("NftAuctionProxy", [NftAuction]);

    m.call(NftAuction, "initialize", [feeRecipient,founder]);

    return { NftAuction ,NftAuctionProxy};
});