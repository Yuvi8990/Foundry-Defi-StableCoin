//SPDX-License-Identifier: MIT

pragma solidity ^0.8.34;

import {Test} from "forge-std/Test.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockFailedMintDSC} from "../mocks/MockDSC-FailedMint.sol";
import {MockV3Aggregator} from "../mocks/MockV3Aggregator.sol";

contract DSCEngineTest is Test {
    DeployDSC deployer;
    DecentralizedStableCoin dsc;
    DSCEngine engine;
    HelperConfig config;
    address ethUsdPriceFeed;
    address weth;

    address public USER = makeAddr("user");
    address public TEST_ADDRESS = makeAddr("test");
    address public LIQUIDATOR = makeAddr("liquidator");

    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant NULL_COLLATERAL = 0;
    uint256 public constant STARTING_ERC20_BALANCE = 10 ether;
    uint256 public constant DSC_MINTED = 10000e18;
    uint256 public constant NULL_DSC_MINTED = 0;
    uint256 public constant TOO_MUCH_DSC_MINTED = 40000e18;
    uint256 public constant LIQUIDATOR_ERC20_BALANCE = 40 ether;
    uint256 public constant LIQUIDATOR_SPEND_ON_DSC = 20 ether;
    uint256 public constant TOKENS_TO_LIQUIDATE = 5000e18;
    uint256 public constant LIQUIDATOR_TOKEN_PURCHASE = 6000e18;

    function setUp() public {
        deployer = new DeployDSC();
        (dsc, engine, config) = deployer.run();
        (ethUsdPriceFeed,, weth,,) = config.activeNetworkConfig();

        ERC20Mock(weth).mint(USER, STARTING_ERC20_BALANCE);
    }

    /*//////////////////////////////////////////////////////////////
                      CONSTRUCTOR/DEPLOYMENT TESTS
    //////////////////////////////////////////////////////////////*/
    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testRevertsIfTokenLengthDoesntMatchPriceFeeds() public returns (DSCEngine test_engine) {
        tokenAddresses = [USER, TEST_ADDRESS];
        priceFeedAddresses = [USER];
        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength.selector);
        test_engine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    /*//////////////////////////////////////////////////////////////
                            PRICE-FEED TESTS
    //////////////////////////////////////////////////////////////*/

    function testGetUsdValueofCollateral() public view {
        uint256 ethAmount = 15e18;
        // 15e18 * 2000/ETH = 30,000e18 units
        uint256 expectedUsdValue = 30000e18;
        uint256 actualUsdValue = engine.getUsdValueOfCollateral(weth, ethAmount);
        assertEq(expectedUsdValue, actualUsdValue);
    }

    function testGetTokenAmountFromUsd() public view {
        uint256 usdAmount = 100e18;
        uint256 expectedTokenAmount = 5e16;
        uint256 actualTokenAmount = engine.getTokenAmountFromUsd(weth, usdAmount);
        assertEq(expectedTokenAmount, actualTokenAmount);
    }

    /*//////////////////////////////////////////////////////////////
                        DEPOSIT-COLLATERAL TESTS
    //////////////////////////////////////////////////////////////*/

    function testRevertsIfCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);

        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.depositCollateral(weth, NULL_COLLATERAL);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        address wdai = 0x14866185B1962B63C3Ea9E03Bc1da838bab34C19;
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NotAllowedToken.selector);
        engine.depositCollateral(wdai, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testCanDepositCollateralWithoutMinting() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        assertEq(dsc.balanceOf(USER), 0);
    }

    function testCanDepositedCollateralAndGetAccountInfo() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, DSC_MINTED);
        vm.stopPrank();
        uint256 expectedDSCminted = DSC_MINTED;
        uint256 expectedcollateralvalue = 20000e18;
        (uint256 actualDscMinted, uint256 actualCollateralValue) = engine.getAccountinfo(USER);
        assertEq(expectedDSCminted, actualDscMinted);
        assertEq(expectedcollateralvalue, actualCollateralValue);
    }

    function testRevertsIfTransferFromFails() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        vm.mockCall(
            weth,
            abi.encodeWithSelector(IERC20.transferFrom.selector, USER, address(engine), AMOUNT_COLLATERAL),
            abi.encode(false)
        );
        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                         MINT-DSC TESTS
    //////////////////////////////////////////////////////////////*/

    modifier depositCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    function testRevertsIfMintAmountIsZero() public depositCollateral {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.mintDSC(NULL_DSC_MINTED);
        vm.stopPrank();
    }

    function testRevertsIfMintAmountBreaksHealthFactor() public depositCollateral {
        uint256 expectedHealthFactor = 25e16;
        vm.startPrank(USER);
        vm.expectRevert(
            (abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, expectedHealthFactor))
        );
        engine.mintDSC(TOO_MUCH_DSC_MINTED);
        vm.stopPrank();
    }

    function testCanMintDsc() public depositCollateral {
        vm.startPrank(USER);
        engine.mintDSC(DSC_MINTED);
        vm.stopPrank();
        assertEq(DSC_MINTED, dsc.balanceOf(USER));
    }

    function testRevertIfMintFails() public {
        vm.startPrank(USER);
        MockFailedMintDSC mockDsc = new MockFailedMintDSC();
        tokenAddresses = [weth];
        priceFeedAddresses = [ethUsdPriceFeed];
        DSCEngine mockEngine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(mockDsc));
        mockDsc.transferOwnership(address(mockEngine));

        ERC20Mock(weth).approve(address(mockEngine), AMOUNT_COLLATERAL);
        mockEngine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__MintFailed.selector);
        mockEngine.mintDSC(DSC_MINTED);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                             BURN-DSC TESTS
    //////////////////////////////////////////////////////////////*/

    modifier depositedCollateralAndMintedDsc() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, DSC_MINTED);
        vm.stopPrank();
        _;
    }

    function testRevertsIfBurnAmountIsZero() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.burnDSC(0);
        vm.stopPrank();
    }

    function testCantBurnMoreThanUserHas() public {
        vm.prank(USER);
        vm.expectRevert();
        engine.burnDSC(DSC_MINTED);
    }

    function testCanBurnDsc() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        dsc.approve(address(engine), DSC_MINTED);
        engine.burnDSC(DSC_MINTED);
        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), 0);
        (uint256 totalDscMinted,) = engine.getAccountinfo(USER);
        assertEq(totalDscMinted, 0);
    }

    /*//////////////////////////////////////////////////////////////
                        REDEEM-COLLATERAL TESTS
    //////////////////////////////////////////////////////////////*/

    function testMustRedeemMoreThanZero() public depositCollateral {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.redeemCollateral(weth, NULL_COLLATERAL);
        vm.stopPrank();
    }

    function testCanRedeemCollateral() public depositCollateral {
        vm.startPrank(USER);
        engine.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();

        assertEq(ERC20Mock(weth).balanceOf(USER), STARTING_ERC20_BALANCE);
        assertEq(engine.getCollateralBalanceOfUser(USER, weth), 0);
    }

    function testRevertsIfRedeemAmountBreaksHealthFactor() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        uint256 expectedHealthFactor = engine.calculateHealthFactor(DSC_MINTED, 0);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, expectedHealthFactor));
        engine.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testCanRedeemDepositedCollateralAndBurnDsc() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        dsc.approve(address(engine), DSC_MINTED);
        engine.redeemCollateralByBurningDsc(weth, AMOUNT_COLLATERAL, DSC_MINTED);
        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), 0);
        assertEq(ERC20Mock(weth).balanceOf(USER), STARTING_ERC20_BALANCE);
    }

    /*//////////////////////////////////////////////////////////////
                        VIEW & GETTER TESTS
    //////////////////////////////////////////////////////////////*/

    function testGetAccountCollateralValue() public depositCollateral {
        uint256 collateralValue = engine.getAccountCollateralValue(USER);
        uint256 expectedCollateralValue = engine.getUsdValueOfCollateral(weth, AMOUNT_COLLATERAL);
        assertEq(collateralValue, expectedCollateralValue);
    }

    function testGetCollateralBalanceOfUser() public depositCollateral {
        assertEq(engine.getCollateralBalanceOfUser(USER, weth), AMOUNT_COLLATERAL);
    }

    function testGetLiquidationThreshold() public view {
        assertEq(engine.getLiquidationThreshold(), 50);
    }

    function testGetMinHealthFactor() public view {
        assertEq(engine.getMinHealthFactor(), 1e18);
    }

    function testGetHealthFactor() public depositedCollateralAndMintedDsc {
        assertEq(engine.getHealthFactor(USER), engine.getMinHealthFactor());
    }

    function testCalculateHealthFactorWithZeroDsc() public view {
        uint256 collateralValueInUsd = engine.getUsdValueOfCollateral(weth, AMOUNT_COLLATERAL);
        assertEq(engine.calculateHealthFactor(NULL_DSC_MINTED, collateralValueInUsd), type(uint256).max);
    }

    /*//////////////////////////////////////////////////////////////
                           LIQUIDATION TESTS
    //////////////////////////////////////////////////////////////*/

    function testCantLiquidateGoodHealthFactor() public depositedCollateralAndMintedDsc {
        vm.prank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorOk.selector);
        engine.liquidate(weth, USER, DSC_MINTED);
    }

    function testMustImproveHealthFactorOnLiquidation() public depositedCollateralAndMintedDsc {
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1050e8);
        ERC20Mock(weth).mint(LIQUIDATOR, LIQUIDATOR_ERC20_BALANCE);

        vm.startPrank(LIQUIDATOR);
        ERC20Mock(weth).approve(address(engine), LIQUIDATOR_SPEND_ON_DSC);
        engine.depositCollateralAndMintDsc(weth, LIQUIDATOR_SPEND_ON_DSC, LIQUIDATOR_TOKEN_PURCHASE);

        dsc.approve(address(engine), TOKENS_TO_LIQUIDATE);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorNotImproved.selector);
        engine.liquidate(weth, USER, TOKENS_TO_LIQUIDATE);
        vm.stopPrank();
    }

    modifier liquidated() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, DSC_MINTED);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1500e8); // 10 ETH = $15,000 -> HF = 0.75
        ERC20Mock(weth).mint(LIQUIDATOR, LIQUIDATOR_ERC20_BALANCE);

        vm.startPrank(LIQUIDATOR);
        ERC20Mock(weth).approve(address(engine), LIQUIDATOR_SPEND_ON_DSC);
        engine.depositCollateralAndMintDsc(weth, LIQUIDATOR_SPEND_ON_DSC, DSC_MINTED);
        dsc.approve(address(engine), DSC_MINTED);
        engine.liquidate(weth, USER, DSC_MINTED);
        vm.stopPrank();
        _;
    }

    function testLiquidationPayoutIsCorrect() public liquidated {
        uint256 tokenAmount = engine.getTokenAmountFromUsd(weth, DSC_MINTED);
        uint256 bonus = (tokenAmount * engine.getLiquidationBonus()) / engine.getLiquidationPrecision();
        uint256 expectedPayout = tokenAmount + bonus;
        uint256 expectedLiquidatorWethBalance = (LIQUIDATOR_ERC20_BALANCE - LIQUIDATOR_SPEND_ON_DSC) + expectedPayout;

        assertEq(ERC20Mock(weth).balanceOf(LIQUIDATOR), expectedLiquidatorWethBalance);
    }

    function testUserStillHasSomeEthAfterLiquidation() public liquidated {
        uint256 tokenAmount = engine.getTokenAmountFromUsd(weth, DSC_MINTED);
        uint256 bonus = (tokenAmount * engine.getLiquidationBonus()) / engine.getLiquidationPrecision();
        uint256 expectedPayout = tokenAmount + bonus;
        uint256 remainingCollateral = engine.getCollateralBalanceOfUser(USER, weth);

        assertEq(remainingCollateral, AMOUNT_COLLATERAL - expectedPayout);
        assertGt(remainingCollateral, 0);
    }
}
