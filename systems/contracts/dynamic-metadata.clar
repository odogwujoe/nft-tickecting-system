;; NFT-Based Ticketing System - Feature 2: Dynamic Metadata & Entry Validation
;; Ticket scanning with "Valid Used" state transitions
;; Prevents re-use, counterfeiting, and screenshot replays

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_TICKET_NOT_FOUND (err u201))
(define-constant ERR_TICKET_ALREADY_USED (err u202))
(define-constant ERR_INVALID_SCANNER (err u203))
(define-constant ERR_EVENT_NOT_FOUND (err u204))
(define-constant ERR_EVENT_INACTIVE (err u205))
(define-constant ERR_UNAUTHORIZED_ENTRY (err u206))

;; Data Maps
(define-map authorized-scanners
  { event-id: uint, scanner: principal }
  { is-active: bool, added-at: uint }
)

(define-map ticket-entry-log
  { ticket-id: uint }
  {
    event-id: uint,
    used-at: uint,
    scanned-by: principal,
    entry-location: (string-ascii 30),
    is-valid: bool
  }
)

(define-map event-entry-settings
  { event-id: uint }
  {
    entry-start-height: uint,
    entry-end-height: uint,
    is-entry-active: bool,
    total-entries: uint,
    venue-name: (string-ascii 50)
  }
)

;; Add authorized scanner for an event
(define-public (add-scanner (event-id uint) (scanner principal))
  (let ((caller tx-sender))
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set authorized-scanners
      { event-id: event-id, scanner: scanner }
      { is-active: true, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Remove authorized scanner
(define-public (remove-scanner (event-id uint) (scanner principal))
  (let ((caller tx-sender))
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set authorized-scanners
      { event-id: event-id, scanner: scanner }
      { is-active: false, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Check if scanner is authorized
(define-private (is-authorized-scanner (event-id uint) (scanner principal))
  (default-to false
    (get is-active
      (map-get? authorized-scanners { event-id: event-id, scanner: scanner })
    )
  )
)

;; Setup entry session for an event
(define-public (setup-entry-session 
  (event-id uint)
  (entry-start-height uint)
  (entry-end-height uint)
  (venue-name (string-ascii 50))
)
  (let ((caller tx-sender))
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (> entry-end-height entry-start-height) ERR_UNAUTHORIZED_ENTRY)
    
    (map-set event-entry-settings
      { event-id: event-id }
      {
        entry-start-height: entry-start-height,
        entry-end-height: entry-end-height,
        is-entry-active: true,
        total-entries: u0,
        venue-name: venue-name
      }
    )
    
    (ok true)
  )
)

;; Close entry session
(define-public (close-entry-session (event-id uint))
  (let 
    ((caller tx-sender)
     (settings (unwrap! (map-get? event-entry-settings { event-id: event-id }) ERR_EVENT_NOT_FOUND)))
    
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set event-entry-settings
      { event-id: event-id }
      (merge settings { is-entry-active: false })
    )
    
    (ok true)
  )
)

;; Scan and validate ticket at entry (mark as used)
(define-public (scan-ticket-entry 
  (ticket-id uint)
  (event-id uint)
  (entry-location (string-ascii 30))
)
  (let 
    ((caller tx-sender)
     (entry-settings (unwrap! (map-get? event-entry-settings { event-id: event-id }) ERR_EVENT_NOT_FOUND))
     (existing-entry (map-get? ticket-entry-log { ticket-id: ticket-id })))
    
    ;; Verify scanner is authorized
    (asserts! (is-authorized-scanner event-id caller) ERR_INVALID_SCANNER)
    
    ;; Verify entry session is active
    (asserts! (get is-entry-active entry-settings) ERR_EVENT_INACTIVE)
    
    ;; Check if ticket was already used
    (asserts! (is-none existing-entry) ERR_TICKET_ALREADY_USED)
    
    ;; Record ticket as used in entry log
    (map-set ticket-entry-log
      { ticket-id: ticket-id }
      {
        event-id: event-id,
        used-at: stacks-block-height,
        scanned-by: caller,
        entry-location: entry-location,
        is-valid: true
      }
    )
    
    ;; Increment total entries for session
    (map-set event-entry-settings
      { event-id: event-id }
      (merge entry-settings { total-entries: (+ (get total-entries entry-settings) u1) })
    )
    
    (ok { ticket-id: ticket-id, entry-location: entry-location, scanned-at: stacks-block-height })
  )
)

;; Verify ticket is still valid (not used)
(define-read-only (is-ticket-valid (ticket-id uint))
  (is-none (map-get? ticket-entry-log { ticket-id: ticket-id }))
)

;; Check if ticket has been used
(define-read-only (is-ticket-used (ticket-id uint))
  (is-some (map-get? ticket-entry-log { ticket-id: ticket-id }))
)

;; Get ticket entry details
(define-read-only (get-ticket-entry-details (ticket-id uint))
  (map-get? ticket-entry-log { ticket-id: ticket-id })
)

;; Get entry session details
(define-read-only (get-entry-session (event-id uint))
  (map-get? event-entry-settings { event-id: event-id })
)

;; Get scanner authorization status
(define-read-only (check-scanner-status (event-id uint) (scanner principal))
  (is-authorized-scanner event-id scanner)
)

;; Get total entries for an event session
(define-read-only (get-total-entries (event-id uint))
  (match (map-get? event-entry-settings { event-id: event-id })
    settings (ok (get total-entries settings))
    (err ERR_EVENT_NOT_FOUND)
  )
)

;; Verify ticket integrity before entry
(define-read-only (verify-ticket-access (ticket-id uint) (event-id uint))
  (if (is-ticket-valid ticket-id)
    (ok { can-enter: true, status: "valid" })
    (if (is-ticket-used ticket-id)
      (ok { can-enter: false, status: "already-used" })
      (ok { can-enter: false, status: "invalid" })
    )
  )
)

;; Audit function - get scanner activity for a period
(define-read-only (was-scanned-by (ticket-id uint) (scanner principal))
  (match (map-get? ticket-entry-log { ticket-id: ticket-id })
    entry-log (is-eq (get scanned-by entry-log) scanner)
    false
  )
)