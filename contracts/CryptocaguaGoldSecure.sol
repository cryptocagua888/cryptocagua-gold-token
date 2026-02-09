// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

/**
 * @title Cryptocagua Gold (GLDCC) - Secure Version
 * @dev BEP-20 Token con 0.45% fee y protecciones para holders
 */
contract CryptocaguaGoldSecure is ERC20, ERC20Burnable, Ownable, ReentrancyGuard {
    // ==========================================
    // State Variables
    // ==========================================
    
    address public feeCollector; // 🟡 PUEDES CAMBIAR: Dirección que recibe las fees
    
    uint16 public constant FEE_BPS = 45; // 0.45% - 🟡 PUEDES CAMBIAR el porcentaje
    uint16 public constant BPS_DENOMINATOR = 10000;
    
    // Supply cap para proteger contra inflación - 🟡 PUEDES CAMBIAR el máximo supply
    uint256 public constant MAX_SUPPLY = 10_000_000 * 10 ** 18; // 10 millones
    
    // Timelock para cambios importantes - 🟡 PUEDES CAMBIAR el tiempo de espera
    uint256 public constant CHANGE_DELAY = 2 days;
    
    address public pendingFeeCollector;
    uint256 public feeCollectorChangeTime;
    
    // Exclusions con transparencia
    mapping(address => bool) public isExcludedFromFee;
    address[] public excludedAccounts; // Para transparencia
    
    // Minting limitado - 🟡 PUEDES CAMBIAR el límite de minting
    bool public mintingFinished = false;
    uint256 public mintingCap = 2_000_000 * 10 ** 18; // Puede mintear hasta 2M adicionales
    
    // ==========================================
    // Events
    // ==========================================
    
    event FeeCollectorChangeScheduled(address indexed newCollector, uint256 executeTime);
    event FeeCollectorUpdated(address indexed oldCollector, address indexed newCollector);
    event FeeExemptionUpdated(address indexed account, bool exempted);
    event MintingFinished();
    event EmergencyPause(bool paused);
    
    // ==========================================
    // Modifiers
    // ==========================================
    
    modifier mintingEnabled() {
        require(!mintingFinished, "Minting finished forever");
        _;
    }
    
    // Pausa de emergencia - 🟡 PUEDES CAMBIAR la lógica de pausa
    bool public paused = false;
    
    modifier whenNotPaused() {
        require(!paused, "Contract is paused");
        _;
    }
    
    // ==========================================
    // Constructor - 🟡 ATENCIÓN: Aquí defines el Owner inicial
    // ==========================================
    
    constructor(address initialOwner) 
        ERC20("Cryptocagua Gold Secure", "GLDCC-S") // 🟡 PUEDES CAMBIAR nombre y símbolo
        Ownable(initialOwner) 
    {
        require(initialOwner != address(0), "Owner cannot be zero address");
        
        // 🟡 El fee collector inicial será el owner
        feeCollector = initialOwner;
        
        // Exclusions iniciales
        _excludeFromFee(initialOwner, true);
        _excludeFromFee(address(this), true);
        _excludeFromFee(feeCollector, true); // Redundante pero segura
        
        // Mint inicial controlado - 🟡 PUEDES CAMBIAR la cantidad inicial
        uint256 initialMint = 1_000_000 * 10 ** decimals();
        require(initialMint <= MAX_SUPPLY, "Initial mint exceeds max supply");
        _mint(initialOwner, initialMint);
    }
    
    // ==========================================
    // Funciones Públicas (Transparencia)
    // ==========================================
    
    /**
     * @dev Devuelve lista de cuentas excluidas con estado
     */
    function getAllExcludedAccounts() external view returns (address[] memory, bool[] memory) {
        address[] memory accounts = new address[](excludedAccounts.length);
        bool[] memory statuses = new bool[](excludedAccounts.length);
        
        for (uint256 i = 0; i < excludedAccounts.length; i++) {
            accounts[i] = excludedAccounts[i];
            statuses[i] = isExcludedFromFee[excludedAccounts[i]];
        }
        
        return (accounts, statuses);
    }
    
    /**
     * @dev Verifica si hay cambio de fee collector pendiente
     */
    function hasPendingFeeCollectorChange() external view returns (bool) {
        return pendingFeeCollector != address(0);
    }
    
    // ==========================================
    // Funciones del Owner (Con limitaciones)
    // ==========================================
    
    /**
     * @dev Mint limitado con cap máximo - 🟡 Owner puede usar esta función
     */
    function mint(address to, uint256 amount) 
        external 
        onlyOwner 
        mintingEnabled 
        nonReentrant 
        whenNotPaused 
    {
        require(to != address(0), "Cannot mint to zero address");
        require(amount > 0, "Amount must be positive");
        require(totalSupply() + amount <= MAX_SUPPLY, "Exceeds max supply");
        require(totalSupply() + amount <= mintingCap, "Exceeds minting cap");
        
        _mint(to, amount);
    }
    
    /**
     * @dev Finaliza minting permanentemente - 🟡 Owner puede usar esta función
     */
    function finishMinting() external onlyOwner {
        require(!mintingFinished, "Minting already finished");
        mintingFinished = true;
        emit MintingFinished();
    }
    
    /**
     * @dev Programa cambio de fee collector (timelock) - 🟡 Owner puede usar
     */
    function scheduleFeeCollectorChange(address _newFeeCollector) 
        external 
        onlyOwner 
        whenNotPaused 
    {
        require(_newFeeCollector != address(0), "Fee collector cannot be zero address");
        require(_newFeeCollector != feeCollector, "Already set to this address");
        
        pendingFeeCollector = _newFeeCollector;
        feeCollectorChangeTime = block.timestamp + CHANGE_DELAY;
        
        emit FeeCollectorChangeScheduled(_newFeeCollector, feeCollectorChangeTime);
    }
    
    /**
     * @dev Ejecuta cambio de fee collector después del delay
     * 🟡 CUALQUIERA puede ejecutar después del tiempo de espera
     */
    function executeFeeCollectorChange() external whenNotPaused {
        require(block.timestamp >= feeCollectorChangeTime, "Delay not passed");
        require(pendingFeeCollector != address(0), "No pending change");
        
        address oldCollector = feeCollector;
        feeCollector = pendingFeeCollector;
        
        // Excluir al nuevo collector automáticamente
        _excludeFromFee(pendingFeeCollector, true);
        
        pendingFeeCollector = address(0);
        feeCollectorChangeTime = 0;
        
        emit FeeCollectorUpdated(oldCollector, feeCollector);
    }
    
    /**
     * @dev Cancela cambio pendiente de fee collector - 🟡 Solo Owner
     */
    function cancelFeeCollectorChange() external onlyOwner {
        require(pendingFeeCollector != address(0), "No pending change");
        
        pendingFeeCollector = address(0);
        feeCollectorChangeTime = 0;
    }
    
    /**
     * @dev Excluye/Incluye de fees con transparencia - 🟡 Solo Owner
     */
    function setExcludedFromFee(address account, bool excluded) 
        external 
        onlyOwner 
        whenNotPaused 
    {
        _excludeFromFee(account, excluded);
        emit FeeExemptionUpdated(account, excluded);
    }
    
    /**
     * @dev Batch exclude para DEX pairs - 🟡 Solo Owner
     */
    function batchExcludeFromFee(address[] calldata accounts, bool excluded) 
        external 
        onlyOwner 
        whenNotPaused 
    {
        for (uint256 i = 0; i < accounts.length; i++) {
            _excludeFromFee(accounts[i], excluded);
            emit FeeExemptionUpdated(accounts[i], excluded);
        }
    }
    
    // ==========================================
    // Funciones de Emergencia - 🟡 Solo Owner
    // ==========================================
    
    function emergencyPause(bool _paused) external onlyOwner {
        paused = _paused;
        emit EmergencyPause(_paused);
    }
    
    /**
     * @dev Recupera tokens ERC20 enviados por error - 🟡 Solo Owner
     */
    function recoverERC20(address tokenAddress, uint256 amount) 
        external 
        onlyOwner 
        nonReentrant 
    {
        require(tokenAddress != address(this), "Cannot recover own token");
        IERC20(tokenAddress).transfer(owner(), amount);
    }
    
    // ==========================================
    // Lógica Core (Override)
    // ==========================================
    
    function _update(address from, address to, uint256 value) 
        internal 
        override 
        whenNotPaused 
    {
        require(from != address(0) || to != address(0), "Invalid transfer");
        
        // Mint/Burn sin fees
        if (from == address(0) || to == address(0)) {
            super._update(from, to, value);
            return;
        }
        
        // Check exclusions
        bool takeFee = true;
        if (isExcludedFromFee[from] || isExcludedFromFee[to]) {
            takeFee = false;
        }
        
        if (takeFee) {
            // 🟡 Aquí se calcula y aplica el fee del 0.45%
            uint256 feeAmount = (value * FEE_BPS) / BPS_DENOMINATOR;
            uint256 transferAmount = value - feeAmount;
            
            // Transfer fee al feeCollector
            super._update(from, feeCollector, feeAmount);
            
            // Transfer remainder al destinatario
            super._update(from, to, transferAmount);
        } else {
            // Transfer sin fee
            super._update(from, to, value);
        }
    }
    
    // ==========================================
    // Funciones Internas
    // ==========================================
    
    function _excludeFromFee(address account, bool excluded) internal {
        isExcludedFromFee[account] = excluded;
        
        // Mantener array de excluidos para transparencia
        bool alreadyExists = false;
        for (uint256 i = 0; i < excludedAccounts.length; i++) {
            if (excludedAccounts[i] == account) {
                alreadyExists = true;
                break;
            }
        }
        
        if (!alreadyExists && account != address(0)) {
            excludedAccounts.push(account);
        }
    }
    
    // ==========================================
    // Renuncia de Ownership con protección
    // ==========================================
    
    /**
     * @dev Override para asegurar minting terminado antes de renunciar
     * 🟡 Owner puede renunciar cuando quiera (con condiciones)
     */
    function renounceOwnership() public override onlyOwner {
        require(mintingFinished, "Cannot renounce while minting enabled");
        require(pendingFeeCollector == address(0), "Pending fee collector change");
        super.renounceOwnership();
    }
}
