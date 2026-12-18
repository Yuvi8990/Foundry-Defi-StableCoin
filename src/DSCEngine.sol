//SPDX-License-Identifier: MIT

// Layout of Contract:
// 1. Version
// 2. Imports
// 3. Interfaces, Libraries, Contracts
// 4. Errors
// 5. Type declarations
// 6. State variables
// 7. Events
// 8. Modifiers
// 9. Functions

// Layout of Functions:
// constructor
// receive function (if exists)
// fallback function (if exists)
// external
// public
// internal
// private

// View & pure functions

pragma solidity 0.8.34;

/*//////////////////////////////////////////////////////////////
                                IMPORTS
//////////////////////////////////////////////////////////////*/
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";

/**
 * @title DSCEngine
 * @author Yuvraj Singh
 *
 * This system is designed to be as minimal as possible, and still have the tokens maintain a dollar status quo; i.e 1 token == 1$ peg
 * This stableCoin has the properties:
 * - Exogenous Collateral
 * - Dollar Pegged
 * - Algorithmically Stable
 *
 * It is similar to DAI if DAI had no governance, no fees, and was only backed by WETH and
 * WBTC.
 *
 * Our DSC system should always be "overCollateralized". At no point, should the value of
 * all collateral <= the $ backed value of all the DSC
 *
 * @notice This contract is the core of the DSC System. It handles all the logic for mining
 * and reedeming DSC, as well as depositing and withdrawing collateral.
 * @notice This contract is VERY loosely based on the MakerDAO DSS (DAI) system.
 */

contract DSCEngine is ReentrancyGuard {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/
    error DSCEngine__NeedsMoreThanZero();
    error DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength();
    error DSCEngine__NotAllowedToken();
    error DSCEngine__TransferFailed();
    error DSCEngine__BreaksHealthFactor(uint256 healthFactor);
    error DSCEngine__MintFailed();
    error DSCEngine__HealthFactorOk();
    error DSCEngine__HealthFactorNotImproved();

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/
    uint256 private constant ADDITIONAL_FEED_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    uint256 private constant LIQUIDATION_THRESHOLD = 50;
    uint256 private constant LIQUIDATION_PRECISION = 100;
    uint256 private constant MIN_HEALTH_FACTOR = 1e18;
    uint256 private constant LIQUIDATION_BONUS = 10;

    mapping(address token => address priceFeed) private s_priceFeeds;
    mapping(address user => mapping(address token => uint256 amount)) private s_collateralDeposited;
    mapping(address user => uint256 amountOfDscToMint) private s_DSCMinted;

    address[] private s_collateralTokens;

    DecentralizedStableCoin private immutable i_dsc;

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/
    event CollateralDeposited(address indexed user, address indexed token, uint256 indexed amount);
    event CollateralReedemed(
        address indexed redeemedFrom, address indexed redeemedTo, address indexed token, uint256 amount
    );

    /*//////////////////////////////////////////////////////////////
                               MODIFIERS
    //////////////////////////////////////////////////////////////*/
    modifier moreThanZero(uint256 amount) {
        if (amount == 0) {
            revert DSCEngine__NeedsMoreThanZero();
        }
        _;
    }

    modifier isAllowedToken(address token) {
        if (s_priceFeeds[token] == address(0)) {
            revert DSCEngine__NotAllowedToken();
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
                               FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    constructor(address[] memory tokenAddresses, address[] memory priceFeedAddresses, address dscAddress) {
        if (tokenAddresses.length != priceFeedAddresses.length) {
            revert DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength();
        }
        //loop through token-addresses to update our mapping
        for (uint256 i = 0; i < tokenAddresses.length; i++) {
            s_priceFeeds[tokenAddresses[i]] = priceFeedAddresses[i];
            s_collateralTokens.push(tokenAddresses[i]);
        }

        i_dsc = DecentralizedStableCoin(dscAddress);
    }

    /*/////////////////////////////////////
              EXTERNAL FUNCTIONS
    /////////////////////////////////////*/

    /**
     *
     * @param tokenCollateralAddress The address of the "canonical token contract" for the token type to deposit as collateral
     * @param amountOfCollateral The amount of collateral to deposit
     * @param amountOfDscToMint The amount of decentralized stablecoin to mint
     * @notice This function deposits collateral and mint DSC in one transaction
     */
    function depositCollateralAndMintDsc(
        address tokenCollateralAddress,
        uint256 amountOfCollateral,
        uint256 amountOfDscToMint
    ) external {
        depositCollateral(tokenCollateralAddress, amountOfCollateral);
        mintDSC(amountOfDscToMint);
    }

    /**
     * @notice follows CEI
     * @param tokenCollateralAddress - The address of the token to deposit as collateral
     * @param amountOfCollateral - The amount of collateral to deposit
     */
    function depositCollateral(address tokenCollateralAddress, uint256 amountOfCollateral)
        public
        moreThanZero(amountOfCollateral)
        isAllowedToken(tokenCollateralAddress)
        nonReentrant
    {
        s_collateralDeposited[msg.sender][tokenCollateralAddress] += amountOfCollateral;
        emit CollateralDeposited(msg.sender, tokenCollateralAddress, amountOfCollateral);

        bool success = IERC20(tokenCollateralAddress).transferFrom(msg.sender, address(this), amountOfCollateral);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
    }

    /**
     * @param tokenCollateralAddress The address of the "canonical token contract" for the token type to deposit as collateral
     * @param amountOfCollateral The amount of collateral to deposit
     * @param amountofDscToBurn The amount of decentralized stablecoin to burn
     * @notice This function burns DSC and redeems the underlying collateral at once
     */

    function redeemCollateralByBurningDsc(
        address tokenCollateralAddress,
        uint256 amountOfCollateral,
        uint256 amountofDscToBurn
    ) external {
        burnDSC(amountofDscToBurn);
        redeemCollateral(tokenCollateralAddress, amountOfCollateral);
    }

    function redeemCollateral(address tokenCollateralAddress, uint256 amountOfCollateral)
        public
        moreThanZero(amountOfCollateral)
        nonReentrant
    {
        _redeemCollateral(tokenCollateralAddress, amountOfCollateral, msg.sender, msg.sender);
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /**
     * @notice follows CEI
     * @param amountOfDscToMint The amount of decentralized stablecoin to mint
     * @notice they must have more collateral value than minimum threshold
     */
    function mintDSC(uint256 amountOfDscToMint) public moreThanZero(amountOfDscToMint) nonReentrant {
        s_DSCMinted[msg.sender] += amountOfDscToMint;
        //if they minted too much(150WETH, 100DSC)
        _revertIfHealthFactorIsBroken(msg.sender);
        bool minted = i_dsc.mint(msg.sender, amountOfDscToMint);
        if (!minted) {
            revert DSCEngine__MintFailed();
        }
    }

    function burnDSC(uint256 amount) public moreThanZero(amount) {
        _burnDsc(amount, msg.sender, msg.sender);
        _revertIfHealthFactorIsBroken(msg.sender); //kinda unecessary
    }

    /**
     * @param collateralTokenType The ERC20 collateral address (or the address of the canonical contract for token type) to liquidate from the user
     * @param user The user-address that broke the health factor
     * @param debtToCover The amount of DSC you want to burn to improve users health factor.
     * If someone is almost undercollateralized or is going to be, this helps us incentivize someone to liquidate their position!
     * @notice You can partially liquidate a user
     * @notice You will get a liquidation bonus for taking the users funds
     * @notice This function working assumes the protocol will be roughly 200% overcollateralized in order for this to work
     * @notice A known bug would be if the protocol would be 100% or less collateralized, then we wouldn't be able to incentivize the liquidators
     *
     * Follows CEI
     *
     */
    function liquidate(address collateralTokenType, address user, uint256 debtToCover)
        external
        moreThanZero(debtToCover)
        nonReentrant
    {
        uint256 startingUserHealthFactor = _healthFactor(user);
        if (startingUserHealthFactor >= MIN_HEALTH_FACTOR) {
            revert DSCEngine__HealthFactorOk();
        }
        // Bad user: $140 ETH, $100 DSC
        // debtToCover = $100
        // $100 of DSC == ??? ETH //0.05 ETH
        uint256 tokenAmountFromDebtCovered = getTokenAmountFromUsd(collateralTokenType, debtToCover);
        // And we give them a 10% bonus, so we are giving the liquidator $110 worth of ETH for 100 DSC
        // We should implement a feature to liquidate in the event the protocol is insolvent

        //0.05 * 0.1 = 0.005. Getting a total of 0.055 ETH as a bonus
        uint256 bonusCollateral = (tokenAmountFromDebtCovered * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;
        uint256 totalCollateralToRedeem = tokenAmountFromDebtCovered + bonusCollateral;
        _redeemCollateral(collateralTokenType, totalCollateralToRedeem, user, msg.sender);

        //Now to burn the dsc
        _burnDsc(debtToCover, user, msg.sender);

        // Health factor checks for ensuring the safety of system
        uint256 endingUserHealthFactor = _healthFactor(user);
        if (endingUserHealthFactor <= startingUserHealthFactor) {
            revert DSCEngine__HealthFactorNotImproved();
        }
        // Also all of this can also sway the liquidators health factor, so we need to check that also
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /*/////////////////////////////////////
            VIEW/GET-ER FUNCTIONS
    /////////////////////////////////////*/
    function getHealthFactor(address user) external view returns (uint256) {
        return _healthFactor(user);
    }

    function getAccountinfo(address user) external view returns (uint256 totalDscMinted, uint256 collateralValueInUsd) {
        (totalDscMinted, collateralValueInUsd) = _getAccountInformation(user);
    }

    function calculateHealthFactor(uint256 totalDscMinted, uint256 collateralValueInUsd)
        external
        pure
        returns (uint256)
    {
        return _calculateHealthFactor(totalDscMinted, collateralValueInUsd);
    }

    function getCollateralBalanceOfUser(address user, address token) external view returns (uint256) {
        return s_collateralDeposited[user][token];
    }

    function getCollateralTokens() external view returns (address[] memory) {
        return s_collateralTokens;
    }

    function getCollateralTokenPriceFeed(address token) external view returns (address) {
        return s_priceFeeds[token];
    }

    function getLiquidationThreshold() external pure returns (uint256) {
        return LIQUIDATION_THRESHOLD;
    }

    function getLiquidationBonus() external pure returns (uint256) {
        return LIQUIDATION_BONUS;
    }

    function getLiquidationPrecision() external pure returns (uint256) {
        return LIQUIDATION_PRECISION;
    }

    function getMinHealthFactor() external pure returns (uint256) {
        return MIN_HEALTH_FACTOR;
    }

    function getPrecision() external pure returns (uint256) {
        return PRECISION;
    }

    function getDsc() external view returns (address) {
        return address(i_dsc);
    }

    /*/////////////////////////////////////
       PRIVATE & INTERNAL VIEW FUNCTIONS
    /////////////////////////////////////*/

    /**
     * @dev Low-level internal function, do not call unless the function calling it
     * is checking for the health factor
     */
    function _burnDsc(uint256 amountDscToBurn, address debtHolder, address dscPayer) private {
        s_DSCMinted[debtHolder] -= amountDscToBurn;
        bool success = i_dsc.transferFrom(dscPayer, address(this), amountDscToBurn);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
        i_dsc.burn(amountDscToBurn);
    }

    function _redeemCollateral(address tokenCollateralAddress, uint256 amountOfCollateral, address from, address to)
        private
    {
        s_collateralDeposited[from][tokenCollateralAddress] -= amountOfCollateral;
        emit CollateralReedemed(from, to, tokenCollateralAddress, amountOfCollateral);

        bool success = IERC20(tokenCollateralAddress).transfer(to, amountOfCollateral);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
    }

    function _getAccountInformation(address user)
        private
        view
        returns (uint256 totalDscMinted, uint256 collateralValueInUsd)
    {
        totalDscMinted = s_DSCMinted[user];
        collateralValueInUsd = getAccountCollateralValue(user);
    }

    /**
     * Returns how close to liquidation a user is
     * If a user goes below 1, then they can get liquidated
     */
    function _healthFactor(address user) private view returns (uint256) {
        //we need to get total dsc minted and total collateral value of user
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = _getAccountInformation(user);
        return _calculateHealthFactor(totalDscMinted, collateralValueInUsd);
    }

    function _calculateHealthFactor(uint256 totalDscMinted, uint256 collateralValueInUsd)
        internal
        pure
        returns (uint256)
    {
        if (totalDscMinted == 0) return type(uint256).max;
        uint256 collateralAdjustedForThreshold = (collateralValueInUsd * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (collateralAdjustedForThreshold * PRECISION) / totalDscMinted;
    }

    function _revertIfHealthFactorIsBroken(address user) internal view {
        uint256 userHealthFactor = _healthFactor(user);
        if (userHealthFactor < MIN_HEALTH_FACTOR) {
            revert DSCEngine__BreaksHealthFactor(userHealthFactor);
        }
    }

    /*/////////////////////////////////////
       PUBLIC & EXTERNAL VIEW FUNCTIONS
    /////////////////////////////////////*/

    function getTokenAmountFromUsd(address token, uint256 usdAmountInWei) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.latestRoundData();
        return (usdAmountInWei * PRECISION) / (uint256(price) * ADDITIONAL_FEED_PRECISION);
    }

    function getAccountCollateralValue(address user) public view returns (uint256 totalCollateralValueInUsd) {
        // loop through each collateral token, get the amount they have deposited, and map it to the price, to get the USD value
        for (uint256 i = 0; i < s_collateralTokens.length; i++) {
            address token = s_collateralTokens[i];
            uint256 amount = s_collateralDeposited[user][token];
            totalCollateralValueInUsd += getUsdValueOfCollateral(token, amount);
        }
        return totalCollateralValueInUsd;
    }

    function getUsdValueOfCollateral(address nativeToken, uint256 amount) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[nativeToken]);
        (, int256 price,,,) = priceFeed.latestRoundData();
        // the return value will be the value*1e8 as chainlink usually does
        // first we need to make the unit of precision from price vlaue to match 1e18 of amount, which in gwei
        return ((uint256(price) * ADDITIONAL_FEED_PRECISION) * amount) / PRECISION;
    }
}
