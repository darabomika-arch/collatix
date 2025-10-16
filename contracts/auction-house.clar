;; Collatix Auction House
;; Handles NFT auctions for liquidated collateral with competitive bidding

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-AUCTION-NOT-FOUND (err u201))
(define-constant ERR-AUCTION-ENDED (err u202))
(define-constant ERR-AUCTION-ACTIVE (err u203))
(define-constant ERR-BID-TOO-LOW (err u204))
(define-constant ERR-CANNOT-BID-OWN-AUCTION (err u205))
(define-constant ERR-AUCTION-NOT-ENDED (err u206))
(define-constant ERR-NO-BIDS (err u207))
(define-constant ERR-INVALID-DURATION (err u208))
(define-constant ERR-TRANSFER-FAILED (err u209))
(define-constant ERR-AUCTION-CANCELLED (err u210))

;; Auction configuration constants
(define-constant MIN-AUCTION-DURATION u604800) ;; 7 days in seconds
(define-constant MAX-AUCTION-DURATION u2592000) ;; 30 days in seconds
(define-constant MIN-BID-INCREMENT u5) ;; 5% minimum bid increment
(define-constant AUCTION-EXTENSION-TIME u3600) ;; 1 hour extension if bid in last hour
(define-constant RESERVE-PRICE-RATIO u50) ;; 50% of collateral value as reserve price

;; Data Variables
(define-data-var next-auction-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-auctions-created uint u0)
(define-data-var total-volume uint u0)

;; Data Maps
(define-map auctions
  { auction-id: uint }
  {
    seller: principal,
    nft-contract: principal,
    nft-id: uint,
    reserve-price: uint,
    current-bid: uint,
    highest-bidder: (optional principal),
    start-time: uint,
    end-time: uint,
    status: (string-ascii 20), ;; "active", "ended", "cancelled"
    loan-id: uint,
    collateral-value: uint
  }
)

(define-map auction-bids
  { auction-id: uint, bidder: principal }
  { bid-amount: uint, timestamp: uint }
)

(define-map user-auctions
  { user: principal }
  { auction-ids: (list 50 uint) }
)

(define-map bid-history
  { auction-id: uint }
  { bid-count: uint, total-bid-value: uint }
)

(define-map auction-settlements
  { auction-id: uint }
  {
    winner: principal,
    winning-bid: uint,
    settlement-time: uint,
    proceeds-distributed: bool
  }
)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-auction-active (auction-id uint))
  (match (map-get? auctions { auction-id: auction-id })
    auction-data
      (let
        (
          (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
          (is-time-valid (and (>= current-time (get start-time auction-data)) (<= current-time (get end-time auction-data))))
          (is-status-active (is-eq (get status auction-data) "active"))
        )
        (and is-time-valid is-status-active)
      )
    false
  )
)

(define-private (calculate-min-bid (current-bid uint))
  (if (is-eq current-bid u0)
    u1000000 ;; 1 STX minimum starting bid
    (+ current-bid (/ (* current-bid MIN-BID-INCREMENT) u100))
  )
)

(define-private (should-extend-auction (auction-id uint))
  (match (map-get? auctions { auction-id: auction-id })
    auction-data
      (let
        (
          (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
          (time-until-end (- (get end-time auction-data) current-time))
        )
        (<= time-until-end AUCTION-EXTENSION-TIME)
      )
    false
  )
)

(define-private (extend-auction (auction-id uint))
  (match (map-get? auctions { auction-id: auction-id })
    auction-data
      (let
        (
          (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
          (new-end-time (+ current-time AUCTION-EXTENSION-TIME))
        )
        (map-set auctions
          { auction-id: auction-id }
          (merge auction-data { end-time: new-end-time })
        )
      )
    false
  )
)

(define-private (update-auction-status (auction-id uint) (new-status (string-ascii 20)))
  (match (map-get? auctions { auction-id: auction-id })
    auction-data
      (map-set auctions
        { auction-id: auction-id }
        (merge auction-data { status: new-status })
      )
    false
  )
)

(define-private (add-user-auction (user principal) (auction-id uint))
  (let
    (
      (current-auctions (default-to { auction-ids: (list) } (map-get? user-auctions { user: user })))
      (updated-auctions (unwrap-panic (as-max-len? (append (get auction-ids current-auctions) auction-id) u50)))
    )
    (map-set user-auctions { user: user } { auction-ids: updated-auctions })
  )
)

;; Public Functions

;; Create a new auction for liquidated NFT collateral
(define-public (create-auction (nft-contract principal) (nft-id uint) (collateral-value uint) (loan-id uint) (auction-duration uint))
  (let
    (
      (auction-id (var-get next-auction-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (end-time (+ current-time auction-duration))
      (reserve-price (/ (* collateral-value RESERVE-PRICE-RATIO) u100))
    )
    ;; Validation checks
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (>= auction-duration MIN-AUCTION-DURATION) ERR-INVALID-DURATION)
    (asserts! (<= auction-duration MAX-AUCTION-DURATION) ERR-INVALID-DURATION)
    
    ;; Create auction record
    (map-set auctions
      { auction-id: auction-id }
      {
        seller: tx-sender,
        nft-contract: nft-contract,
        nft-id: nft-id,
        reserve-price: reserve-price,
        current-bid: u0,
        highest-bidder: none,
        start-time: current-time,
        end-time: end-time,
        status: "active",
        loan-id: loan-id,
        collateral-value: collateral-value
      }
    )
    
    ;; Initialize bid history
    (map-set bid-history
      { auction-id: auction-id }
      { bid-count: u0, total-bid-value: u0 }
    )
    
    ;; Add to user's auction list
    (add-user-auction tx-sender auction-id)
    
    ;; Update counters
    (var-set next-auction-id (+ auction-id u1))
    (var-set total-auctions-created (+ (var-get total-auctions-created) u1))
    
    (ok auction-id)
  )
)

;; Place a bid on an active auction
(define-public (place-bid (auction-id uint) (bid-amount uint))
  (let
    (
      (auction-data (unwrap! (map-get? auctions { auction-id: auction-id }) ERR-AUCTION-NOT-FOUND))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (min-bid (calculate-min-bid (get current-bid auction-data)))
      (previous-bidder (get highest-bidder auction-data))
      (previous-bid (get current-bid auction-data))
      (bid-history-data (default-to { bid-count: u0, total-bid-value: u0 } (map-get? bid-history { auction-id: auction-id })))
    )
    ;; Validation checks
    (asserts! (is-auction-active auction-id) ERR-AUCTION-ENDED)
    (asserts! (>= bid-amount min-bid) ERR-BID-TOO-LOW)
    (asserts! (>= bid-amount (get reserve-price auction-data)) ERR-BID-TOO-LOW)
    (asserts! (not (is-eq tx-sender (get seller auction-data))) ERR-CANNOT-BID-OWN-AUCTION)
    
    ;; Transfer bid amount to contract
    (try! (stx-transfer? bid-amount tx-sender (as-contract tx-sender)))
    
    ;; Refund previous highest bidder if exists
    (match previous-bidder
      prev-bidder (try! (stx-transfer? previous-bid (as-contract tx-sender) prev-bidder))
      true
    )
    
    ;; Update auction with new highest bid
    (map-set auctions
      { auction-id: auction-id }
      (merge auction-data
        {
          current-bid: bid-amount,
          highest-bidder: (some tx-sender)
        }
      )
    )
    
    ;; Record individual bid
    (map-set auction-bids
      { auction-id: auction-id, bidder: tx-sender }
      { bid-amount: bid-amount, timestamp: current-time }
    )
    
    ;; Update bid history
    (map-set bid-history
      { auction-id: auction-id }
      {
        bid-count: (+ (get bid-count bid-history-data) u1),
        total-bid-value: (+ (get total-bid-value bid-history-data) bid-amount)
      }
    )
    
    ;; Extend auction if bid placed near end time
    (if (should-extend-auction auction-id)
      (extend-auction auction-id)
      true
    )
    
    (ok { new-highest-bid: bid-amount, previous-bid: previous-bid })
  )
)

;; Finalize an ended auction
(define-public (finalize-auction (auction-id uint))
  (let
    (
      (auction-data (unwrap! (map-get? auctions { auction-id: auction-id }) ERR-AUCTION-NOT-FOUND))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (has-ended (> current-time (get end-time auction-data)))
      (has-bids (is-some (get highest-bidder auction-data)))
      (winning-bid (get current-bid auction-data))
    )
    ;; Validation checks
    (asserts! has-ended ERR-AUCTION-NOT-ENDED)
    (asserts! (is-eq (get status auction-data) "active") ERR-AUCTION-ENDED)
    (asserts! has-bids ERR-NO-BIDS)
    
    ;; Update auction status
    (update-auction-status auction-id "ended")
    
    ;; Record settlement
    (map-set auction-settlements
      { auction-id: auction-id }
      {
        winner: (unwrap-panic (get highest-bidder auction-data)),
        winning-bid: winning-bid,
        settlement-time: current-time,
        proceeds-distributed: false
      }
    )
    
    ;; Update total volume
    (var-set total-volume (+ (var-get total-volume) winning-bid))
    
    (ok {
      winner: (unwrap-panic (get highest-bidder auction-data)),
      winning-bid: winning-bid,
      nft-contract: (get nft-contract auction-data),
      nft-id: (get nft-id auction-data)
    })
  )
)

;; Cancel an auction (admin only or no bids)
(define-public (cancel-auction (auction-id uint))
  (let
    (
      (auction-data (unwrap! (map-get? auctions { auction-id: auction-id }) ERR-AUCTION-NOT-FOUND))
      (has-bids (is-some (get highest-bidder auction-data)))
      (is-seller (is-eq tx-sender (get seller auction-data)))
    )
    ;; Only owner or seller can cancel, and only if no bids
    (asserts! (or (is-contract-owner) is-seller) ERR-OWNER-ONLY)
    (asserts! (not has-bids) ERR-NO-BIDS)
    (asserts! (is-eq (get status auction-data) "active") ERR-AUCTION-ENDED)
    
    ;; Update status to cancelled
    (update-auction-status auction-id "cancelled")
    
    (ok true)
  )
)

;; Get auction information
(define-read-only (get-auction-info (auction-id uint))
  (map-get? auctions { auction-id: auction-id })
)

;; Get user's bid for specific auction
(define-read-only (get-user-bid (auction-id uint) (user principal))
  (map-get? auction-bids { auction-id: auction-id, bidder: user })
)

;; Get user's auctions
(define-read-only (get-user-auctions (user principal))
  (map-get? user-auctions { user: user })
)

;; Get auction bid history summary
(define-read-only (get-bid-history (auction-id uint))
  (map-get? bid-history { auction-id: auction-id })
)

;; Get auction settlement information
(define-read-only (get-settlement-info (auction-id uint))
  (map-get? auction-settlements { auction-id: auction-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-auctions-created: (var-get total-auctions-created),
    total-volume: (var-get total-volume),
    next-auction-id: (var-get next-auction-id),
    contract-paused: (var-get contract-paused)
  }
)

;; Check if auction is active
(define-read-only (is-auction-active-check (auction-id uint))
  (is-auction-active auction-id)
)

;; Admin function to pause contract
(define-public (pause-contract (pause bool))
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (var-set contract-paused pause)
    (ok pause)
  )
)
