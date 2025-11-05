;; NFT Ticket Royalties on Resale
;; Enforces royalty payments to organizers on secondary ticket sales

(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u300))
(define-constant err-ticket-not-found (err u301))
(define-constant err-invalid-price (err u302))
(define-constant err-ticket-already-used (err u303))
(define-constant err-insufficient-payment (err u304))
(define-constant err-not-owner (err u305))

(define-data-var royalty-percentage uint u10) ;; 10% default

(define-map tickets
    uint
    {
        owner: principal,
        event-id: uint,
        seat-zone: (string-ascii 20),
        original-price: uint,
        is-used: bool,
        organizer: principal,
        mint-block: uint
    }
)

(define-map ticket-listings
    uint
    {
        seller: principal,
        price: uint,
        listed-at: uint,
        active: bool
    }
)

(define-map organizer-earnings
    principal
    uint
)

(define-public (list-ticket-for-resale (ticket-id uint) (sale-price uint))
    (let
        (
            (ticket (unwrap! (map-get? tickets ticket-id) err-ticket-not-found))
        )
        (asserts! (is-eq (get owner ticket) tx-sender) err-not-owner)
        (asserts! (not (get is-used ticket)) err-ticket-already-used)
        (asserts! (> sale-price u0) err-invalid-price)
        
        (map-set ticket-listings ticket-id {
            seller: tx-sender,
            price: sale-price,
            listed-at: stacks-block-height,
            active: true
        })
        (ok true)
    )
)

(define-public (buy-resale-ticket (ticket-id uint))
    (let
        (
            (ticket (unwrap! (map-get? tickets ticket-id) err-ticket-not-found))
            (listing (unwrap! (map-get? ticket-listings ticket-id) err-ticket-not-found))
            (sale-price (get price listing))
            (royalty-amount (/ (* sale-price (var-get royalty-percentage)) u100))
            (seller-amount (- sale-price royalty-amount))
            (organizer (get organizer ticket))
            (seller (get seller listing))
        )
        (asserts! (get active listing) err-not-authorized)
        (asserts! (not (get is-used ticket)) err-ticket-already-used)
        
        ;; Transfer royalty to organizer
        (try! (stx-transfer? royalty-amount tx-sender organizer))
        
        ;; Transfer remaining amount to seller
        (try! (stx-transfer? seller-amount tx-sender seller))
        
        ;; Update ticket ownership
        (map-set tickets ticket-id 
            (merge ticket {owner: tx-sender})
        )
        
        ;; Track organizer earnings
        (map-set organizer-earnings organizer 
            (+ (default-to u0 (map-get? organizer-earnings organizer)) royalty-amount)
        )
        
        ;; Deactivate listing
        (map-set ticket-listings ticket-id 
            (merge listing {active: false})
        )
        
        (ok {
            buyer: tx-sender,
            seller: seller,
            price: sale-price,
            royalty: royalty-amount,
            organizer-paid: organizer
        })
    )
)

(define-public (cancel-listing (ticket-id uint))
    (let
        (
            (listing (unwrap! (map-get? ticket-listings ticket-id) err-ticket-not-found))
        )
        (asserts! (is-eq (get seller listing) tx-sender) err-not-authorized)
        (asserts! (get active listing) err-not-authorized)
        
        (map-set ticket-listings ticket-id 
            (merge listing {active: false})
        )
        (ok true)
    )
)

(define-public (update-royalty-percentage (new-percentage uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
        (asserts! (<= new-percentage u50) err-invalid-price) ;; Max 50%
        (var-set royalty-percentage new-percentage)
        (ok true)
    )
)

(define-read-only (get-ticket-listing (ticket-id uint))
    (map-get? ticket-listings ticket-id)
)

(define-read-only (get-ticket-info (ticket-id uint))
    (map-get? tickets ticket-id)
)

(define-read-only (calculate-royalty (sale-price uint))
    (ok (/ (* sale-price (var-get royalty-percentage)) u100))
)

(define-read-only (get-organizer-earnings (organizer principal))
    (ok (default-to u0 (map-get? organizer-earnings organizer)))
)

(define-read-only (get-current-royalty-rate)
    (ok (var-get royalty-percentage))
)

(define-read-only (is-ticket-available (ticket-id uint))
    (match (map-get? ticket-listings ticket-id)
        listing (ok (and (get active listing) 
                        (match (map-get? tickets ticket-id)
                            ticket (not (get is-used ticket))
                            false)))
        (ok false)
    )
)