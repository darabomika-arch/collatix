;; Collatix Collateral Manager
;; Manages NFT-backed loans, collateral tracking, and liquidation triggers

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-LOAN-NOT-FOUND (err u101))
(define-constant ERR-LOAN-ACTIVE (err u102))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u103))
(define-constant ERR-LOAN-NOT-DEFAULTED (err u104))
(define-constant ERR-INVALID-NFT (err u105))
(define-constant ERR-LOAN-ALREADY-EXISTS (err u106))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u107))
(define-constant ERR-LOAN-LIQUIDATED (err u108))
(define-constant ERR-INVALID-AMOUNT (err u109))
(define-constant ERR-TRANSFER-FAILED (err u110))

;; Loan configuration constants
(define-constant MAX-LTV-RATIO u60) ;; 60% loan-to-value ratio
(define-constant GRACE-PERIOD u518400) ;; 72 hours in seconds (72 * 60 * 60)
(define-constant INTEREST-RATE u500) ;; 5% annual interest (500 basis points)
(define-constant MIN-LOAN-AMOUNT u1000000) ;; 1 STX minimum loan

;; Data Variables
(define-data-var next-loan-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-loans-issued uint u0)
(define-data-var total-collateral-locked uint u0)

;; Data Maps
(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    collateral-contract: principal,
    collateral-id: uint,
    loan-amount: uint,
    outstanding-balance: uint,
    interest-rate: uint,
    created-at: uint,
    due-date: uint,
    last-payment: uint,
    status: (string-ascii 20), ;; "active", "repaid", "defaulted", "liquidated"
    collateral-value: uint
  }
)

(define-map user-loans
  { user: principal }
  { loan-ids: (list 50 uint) }
)

(define-map collateral-registry
  { contract: principal, token-id: uint }
  { loan-id: uint, locked: bool }
)

(define-map loan-payments
  { loan-id: uint, payment-number: uint }
  { amount: uint, timestamp: uint, remaining-balance: uint }
)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-loan-owner (loan-id uint) (user principal))
  (match (map-get? loans { loan-id: loan-id })
    loan-data (is-eq (get borrower loan-data) user)
    false
  )
)

(define-private (calculate-interest (principal-amount uint) (rate uint) (time-elapsed uint))
  ;; Simple interest calculation: P * R * T / 10000 / 31536000 (seconds in year)
  ;; Rate is in basis points (500 = 5%)
  (/ (* (* principal-amount rate) time-elapsed) u315360000000)
)

(define-private (is-loan-defaulted (loan-id uint))
  (match (map-get? loans { loan-id: loan-id })
    loan-data
      (let
        (
          (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
          (grace-end (+ (get due-date loan-data) GRACE-PERIOD))
          (is-overdue (> current-time grace-end))
          (has-outstanding-balance (> (get outstanding-balance loan-data) u0))
        )
        (and is-overdue has-outstanding-balance (is-eq (get status loan-data) "active"))
      )
    false
  )
)

(define-private (update-loan-status (loan-id uint) (new-status (string-ascii 20)))
  (match (map-get? loans { loan-id: loan-id })
    loan-data
      (map-set loans
        { loan-id: loan-id }
        (merge loan-data { status: new-status })
      )
    false
  )
)

(define-private (add-user-loan (user principal) (loan-id uint))
  (let
    (
      (current-loans (default-to { loan-ids: (list) } (map-get? user-loans { user: user })))
      (updated-loans (unwrap-panic (as-max-len? (append (get loan-ids current-loans) loan-id) u50)))
    )
    (map-set user-loans { user: user } { loan-ids: updated-loans })
  )
)

;; Public Functions

;; Create a new loan with NFT collateral
(define-public (create-loan (collateral-contract principal) (collateral-id uint) (loan-amount uint) (collateral-value uint) (loan-duration uint))
  (let
    (
      (loan-id (var-get next-loan-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (due-date (+ current-time loan-duration))
      (ltv-ratio (/ (* loan-amount u100) collateral-value))
    )
    ;; Validation checks
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (>= loan-amount MIN-LOAN-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= ltv-ratio MAX-LTV-RATIO) ERR-INSUFFICIENT-COLLATERAL)
    (asserts! (is-none (map-get? collateral-registry { contract: collateral-contract, token-id: collateral-id })) ERR-LOAN-ALREADY-EXISTS)
    
    ;; Create loan record
    (map-set loans
      { loan-id: loan-id }
      {
        borrower: tx-sender,
        collateral-contract: collateral-contract,
        collateral-id: collateral-id,
        loan-amount: loan-amount,
        outstanding-balance: loan-amount,
        interest-rate: INTEREST-RATE,
        created-at: current-time,
        due-date: due-date,
        last-payment: u0,
        status: "active",
        collateral-value: collateral-value
      }
    )
    
    ;; Register collateral
    (map-set collateral-registry
      { contract: collateral-contract, token-id: collateral-id }
      { loan-id: loan-id, locked: true }
    )
    
    ;; Add to user's loan list
    (add-user-loan tx-sender loan-id)
    
    ;; Update counters
    (var-set next-loan-id (+ loan-id u1))
    (var-set total-loans-issued (+ (var-get total-loans-issued) u1))
    (var-set total-collateral-locked (+ (var-get total-collateral-locked) u1))
    
    ;; Transfer loan amount to borrower
    (try! (stx-transfer? loan-amount (as-contract tx-sender) tx-sender))
    
    (ok loan-id)
  )
)

;; Make a payment towards a loan
(define-public (repay-loan (loan-id uint) (payment-amount uint))
  (let
    (
      (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (time-elapsed (- current-time (get created-at loan-data)))
      (accrued-interest (calculate-interest (get outstanding-balance loan-data) (get interest-rate loan-data) time-elapsed))
      (total-owed (+ (get outstanding-balance loan-data) accrued-interest))
      (new-balance (if (>= payment-amount total-owed) u0 (- total-owed payment-amount)))
    )
    ;; Validation checks
    (asserts! (is-loan-owner loan-id tx-sender) ERR-OWNER-ONLY)
    (asserts! (is-eq (get status loan-data) "active") ERR-LOAN-ACTIVE)
    (asserts! (> payment-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Transfer payment to contract
    (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
    
    ;; Update loan record
    (map-set loans
      { loan-id: loan-id }
      (merge loan-data
        {
          outstanding-balance: new-balance,
          last-payment: current-time,
          status: (if (is-eq new-balance u0) "repaid" "active")
        }
      )
    )
    
    ;; If fully repaid, release collateral
    (if (is-eq new-balance u0)
      (map-set collateral-registry
        { contract: (get collateral-contract loan-data), token-id: (get collateral-id loan-data) }
        { loan-id: loan-id, locked: false }
      )
      true
    )
    
    (ok { remaining-balance: new-balance, payment-accepted: payment-amount })
  )
)

;; Check if a loan is in default
(define-public (check-default (loan-id uint))
  (ok (is-loan-defaulted loan-id))
)

;; Liquidate defaulted collateral (callable by anyone)
(define-public (liquidate-collateral (loan-id uint))
  (let
    (
      (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
    )
    ;; Validation checks
    (asserts! (is-loan-defaulted loan-id) ERR-LOAN-NOT-DEFAULTED)
    (asserts! (not (is-eq (get status loan-data) "liquidated")) ERR-LOAN-LIQUIDATED)
    
    ;; Update loan status to liquidated
    (update-loan-status loan-id "liquidated")
    
    ;; Emit liquidation event data
    (ok {
      loan-id: loan-id,
      borrower: (get borrower loan-data),
      collateral-contract: (get collateral-contract loan-data),
      collateral-id: (get collateral-id loan-data),
      outstanding-balance: (get outstanding-balance loan-data)
    })
  )
)

;; Get loan information
(define-read-only (get-loan-info (loan-id uint))
  (map-get? loans { loan-id: loan-id })
)

;; Get user's loans
(define-read-only (get-user-loans (user principal))
  (map-get? user-loans { user: user })
)

;; Get collateral status
(define-read-only (get-collateral-status (contract principal) (token-id uint))
  (map-get? collateral-registry { contract: contract, token-id: token-id })
)

;; Get contract stats
(define-read-only (get-contract-stats)
  {
    total-loans-issued: (var-get total-loans-issued),
    total-collateral-locked: (var-get total-collateral-locked),
    next-loan-id: (var-get next-loan-id),
    contract-paused: (var-get contract-paused)
  }
)

;; Admin function to pause contract
(define-public (pause-contract (pause bool))
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (var-set contract-paused pause)
    (ok pause)
  )
)
