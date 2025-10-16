;; title: TaxProof Tax Registry Contract
;; version: 1.0.0
;; summary: Core contract for managing immutable tax payment receipts
;; description: Handles taxpayer registration, tax payment submission, receipt generation and verification

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INVALID_TAX_TYPE (err u402))
(define-constant ERR_RECEIPT_ALREADY_EXISTS (err u410))
(define-constant ERR_INVALID_FISCAL_YEAR (err u403))
(define-constant ERR_TAXPAYER_NOT_REGISTERED (err u405))

;; Status constants
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_PENDING "pending")
(define-constant STATUS_VERIFIED "verified")
(define-constant STATUS_REJECTED "rejected")
(define-constant STATUS_SUSPENDED "suspended")

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Data variables
(define-data-var total-receipts uint u0)
(define-data-var total-taxpayers uint u0)
(define-data-var total-amount-collected uint u0)
(define-data-var contract-paused bool false)

;; Tax receipt structure
(define-map tax-receipts 
  uint 
  {
    receipt-id: uint,
    taxpayer-id: principal,
    tax-authority: principal,
    amount: uint,
    tax-type: (string-ascii 50),
    payment-date: uint,
    fiscal-year: uint,
    status: (string-ascii 20),
    receipt-hash: (buff 32),
    created-at: uint
  }
)

;; Taxpayer profiles
(define-map taxpayers 
  principal 
  {
    taxpayer-id: principal,
    registration-date: uint,
    total-payments: uint,
    total-amount-paid: uint,
    last-payment-date: uint,
    status: (string-ascii 20),
    payment-count: uint
  }
)

;; Tax authorities (authorized entities)
(define-map tax-authorities 
  principal 
  {
    authority-id: principal,
    name: (string-ascii 100),
    registration-date: uint,
    is-active: bool,
    receipts-issued: uint,
    total-collected: uint
  }
)

;; Receipt lookup by taxpayer
(define-map taxpayer-receipts
  { taxpayer: principal, receipt-index: uint }
  { receipt-id: uint }
)

;; Receipt hash verification
(define-map receipt-hashes
  (buff 32)
  { receipt-id: uint, exists: bool }
)

;; Tax type definitions
(define-map valid-tax-types
  (string-ascii 50)
  { is-valid: bool }
)

;; Initialize valid tax types
(map-set valid-tax-types "income-tax" { is-valid: true })
(map-set valid-tax-types "property-tax" { is-valid: true })
(map-set valid-tax-types "sales-tax" { is-valid: true })
(map-set valid-tax-types "corporate-tax" { is-valid: true })
(map-set valid-tax-types "capital-gains-tax" { is-valid: true })
(map-set valid-tax-types "excise-tax" { is-valid: true })
(map-set valid-tax-types "payroll-tax" { is-valid: true })

;; Public Functions

;; Register a new taxpayer
(define-public (register-taxpayer)
  (let (
    (caller tx-sender)
    (current-time burn-block-height)
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? taxpayers caller)) ERR_ALREADY_EXISTS)
    
    (map-set taxpayers caller {
      taxpayer-id: caller,
      registration-date: current-time,
      total-payments: u0,
      total-amount-paid: u0,
      last-payment-date: u0,
      status: STATUS_ACTIVE,
      payment-count: u0
    })
    
    (var-set total-taxpayers (+ (var-get total-taxpayers) u1))
    (ok true)
  )
)

;; Register a tax authority (only contract owner)
(define-public (register-tax-authority (authority principal) (name (string-ascii 100)))
  (let (
    (current-time burn-block-height)
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? tax-authorities authority)) ERR_ALREADY_EXISTS)
    
    (map-set tax-authorities authority {
      authority-id: authority,
      name: name,
      registration-date: current-time,
      is-active: true,
      receipts-issued: u0,
      total-collected: u0
    })
    
    (ok true)
  )
)

;; Submit a tax payment and generate receipt
(define-public (submit-tax-payment 
                (taxpayer principal) 
                (amount uint) 
                (tax-type (string-ascii 50)) 
                (fiscal-year uint))
  (let (
    (receipt-id (+ (var-get total-receipts) u1))
    (current-time burn-block-height)
    (tax-authority tx-sender)
    (receipt-data {
      receipt-id: receipt-id,
      taxpayer-id: taxpayer,
      tax-authority: tax-authority,
      amount: amount,
      tax-type: tax-type,
      payment-date: current-time,
      fiscal-year: fiscal-year,
      status: STATUS_PENDING,
      receipt-hash: (keccak256 (concat (concat (unwrap-panic (to-consensus-buff? receipt-id)) 
                                              (unwrap-panic (to-consensus-buff? taxpayer)))
                                      (concat (unwrap-panic (to-consensus-buff? amount)) 
                                              (unwrap-panic (to-consensus-buff? current-time))))),
      created-at: current-time
    })
    (taxpayer-data (unwrap! (map-get? taxpayers taxpayer) ERR_TAXPAYER_NOT_REGISTERED))
    (authority-data (unwrap! (map-get? tax-authorities tax-authority) ERR_UNAUTHORIZED))
  )
    ;; Validation checks
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= fiscal-year u2020) ERR_INVALID_FISCAL_YEAR)
    (asserts! (<= fiscal-year u2030) ERR_INVALID_FISCAL_YEAR)
    (asserts! (is-some (map-get? valid-tax-types tax-type)) ERR_INVALID_TAX_TYPE)
    (asserts! (get is-active authority-data) ERR_UNAUTHORIZED)
    
    ;; Store the receipt
    (map-set tax-receipts receipt-id receipt-data)
    
    ;; Update receipt hash registry
    (map-set receipt-hashes (get receipt-hash receipt-data) {
      receipt-id: receipt-id,
      exists: true
    })
    
    ;; Add to taxpayer's receipt list
    (map-set taxpayer-receipts 
      { taxpayer: taxpayer, receipt-index: (get payment-count taxpayer-data) }
      { receipt-id: receipt-id }
    )
    
    ;; Update taxpayer data
    (map-set taxpayers taxpayer {
      taxpayer-id: taxpayer,
      registration-date: (get registration-date taxpayer-data),
      total-payments: (+ (get total-payments taxpayer-data) u1),
      total-amount-paid: (+ (get total-amount-paid taxpayer-data) amount),
      last-payment-date: current-time,
      status: (get status taxpayer-data),
      payment-count: (+ (get payment-count taxpayer-data) u1)
    })
    
    ;; Update tax authority data
    (map-set tax-authorities tax-authority {
      authority-id: tax-authority,
      name: (get name authority-data),
      registration-date: (get registration-date authority-data),
      is-active: (get is-active authority-data),
      receipts-issued: (+ (get receipts-issued authority-data) u1),
      total-collected: (+ (get total-collected authority-data) amount)
    })
    
    ;; Update global counters
    (var-set total-receipts receipt-id)
    (var-set total-amount-collected (+ (var-get total-amount-collected) amount))
    
    (ok receipt-id)
  )
)

;; Verify and approve a tax payment receipt (tax authority only)
(define-public (verify-receipt (receipt-id uint))
  (let (
    (receipt-data (unwrap! (map-get? tax-receipts receipt-id) ERR_NOT_FOUND))
    (tax-authority tx-sender)
  )
    (asserts! (is-eq tax-authority (get tax-authority receipt-data)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status receipt-data) STATUS_PENDING) ERR_UNAUTHORIZED)
    
    (map-set tax-receipts receipt-id 
      (merge receipt-data { status: STATUS_VERIFIED })
    )
    
    (ok true)
  )
)

;; Add a new valid tax type (contract owner only)
(define-public (add-tax-type (tax-type (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set valid-tax-types tax-type { is-valid: true })
    (ok true)
  )
)

;; Pause/unpause contract (emergency function)
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

;; Read-only functions

;; Get receipt details
(define-read-only (get-receipt (receipt-id uint))
  (map-get? tax-receipts receipt-id)
)

;; Get taxpayer profile
(define-read-only (get-taxpayer-profile (taxpayer principal))
  (map-get? taxpayers taxpayer)
)

;; Get tax authority info
(define-read-only (get-tax-authority (authority principal))
  (map-get? tax-authorities authority)
)

;; Get taxpayer's receipt by index
(define-read-only (get-taxpayer-receipt (taxpayer principal) (receipt-index uint))
  (match (map-get? taxpayer-receipts { taxpayer: taxpayer, receipt-index: receipt-index })
    receipt-ref (map-get? tax-receipts (get receipt-id receipt-ref))
    none
  )
)

;; Verify receipt authenticity by hash
(define-read-only (verify-receipt-hash (receipt-hash (buff 32)))
  (match (map-get? receipt-hashes receipt-hash)
    hash-data (get exists hash-data)
    false
  )
)

;; Get total number of receipts
(define-read-only (get-total-receipts)
  (var-get total-receipts)
)

;; Get total number of registered taxpayers
(define-read-only (get-total-taxpayers)
  (var-get total-taxpayers)
)

;; Get total amount collected
(define-read-only (get-total-amount-collected)
  (var-get total-amount-collected)
)

;; Check if tax type is valid
(define-read-only (is-valid-tax-type (tax-type (string-ascii 50)))
  (match (map-get? valid-tax-types tax-type)
    tax-type-data (get is-valid tax-type-data)
    false
  )
)

;; Get contract status
(define-read-only (get-contract-status)
  {
    total-receipts: (var-get total-receipts),
    total-taxpayers: (var-get total-taxpayers),
    total-amount-collected: (var-get total-amount-collected),
    contract-paused: (var-get contract-paused),
    contract-owner: CONTRACT_OWNER
  }
)

;; Check if taxpayer is registered
(define-read-only (is-taxpayer-registered (taxpayer principal))
  (is-some (map-get? taxpayers taxpayer))
)

;; Check if authority is authorized
(define-read-only (is-authorized-authority (authority principal))
  (match (map-get? tax-authorities authority)
    authority-data (get is-active authority-data)
    false
  )
)
