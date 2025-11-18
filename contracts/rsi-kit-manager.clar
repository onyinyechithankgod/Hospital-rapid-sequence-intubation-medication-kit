;; title: rsi-kit-manager
;; version: 1.0.0
;; summary: Smart contract for managing hospital RSI medication kits
;; description: Manages RSI medication kits, tracks expiration dates, coordinates replacements, and ensures emergency airway management readiness

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_KIT_NOT_FOUND (err u101))
(define-constant ERR_MEDICATION_NOT_FOUND (err u102))
(define-constant ERR_INVALID_QUANTITY (err u103))
(define-constant ERR_EXPIRED_MEDICATION (err u104))
(define-constant ERR_REPLACEMENT_NOT_FOUND (err u105))
(define-constant ERR_SUPPLIER_NOT_FOUND (err u106))
(define-constant ERR_USAGE_NOT_FOUND (err u107))
(define-constant ERR_INVALID_STATUS (err u108))
(define-constant ERR_KIT_NOT_READY (err u109))

;; Kit status constants
(define-constant STATUS_READY u1)
(define-constant STATUS_IN_USE u2)
(define-constant STATUS_NEEDS_RESTOCKING u3)
(define-constant STATUS_EXPIRED_ITEMS u4)
(define-constant STATUS_MAINTENANCE u5)

;; Replacement status constants
(define-constant REPLACEMENT_PENDING u1)
(define-constant REPLACEMENT_ORDERED u2)
(define-constant REPLACEMENT_COMPLETED u3)
(define-constant REPLACEMENT_CANCELLED u4)

;; Expiration alert thresholds (in blocks, approximately 30 days)
(define-constant EXPIRATION_WARNING_THRESHOLD u4320)

;; Data Variables
(define-data-var kit-id-nonce uint u0)
(define-data-var medication-id-nonce uint u0)
(define-data-var usage-id-nonce uint u0)
(define-data-var replacement-id-nonce uint u0)
(define-data-var supplier-id-nonce uint u0)
(define-data-var total-kit-deployments uint u0)

;; Data Maps

;; RSI Kit registry
(define-map kits
  { kit-id: uint }
  {
    identifier: (string-ascii 50),
    location: (string-ascii 100),
    description: (string-ascii 200),
    status: uint,
    medication-count: uint,
    expired-count: uint,
    last-check: uint,
    last-used: uint,
    total-uses: uint,
    created-at: uint,
    updated-at: uint
  }
)

;; Medication inventory
(define-map medications
  { medication-id: uint }
  {
    kit-id: uint,
    name: (string-ascii 100),
    quantity: uint,
    expiration-date: uint,
    lot-number: (string-ascii 50),
    description: (string-ascii 200),
    is-expired: bool,
    added-at: uint,
    updated-at: uint
  }
)

;; Usage records
(define-map usage-logs
  { usage-id: uint }
  {
    kit-id: uint,
    used-by: principal,
    reason: (string-ascii 500),
    successful: bool,
    medications-used: uint,
    notes: (string-ascii 500),
    usage-date: uint
  }
)

;; Replacement requests
(define-map replacement-requests
  { replacement-id: uint }
  {
    kit-id: uint,
    medication-name: (string-ascii 100),
    quantity: uint,
    reason: (string-ascii 200),
    status: uint,
    priority: bool,
    assigned-supplier: (optional uint),
    requested-by: principal,
    requested-at: uint,
    completed-at: uint
  }
)

;; Supplier registry
(define-map suppliers
  { supplier-id: uint }
  {
    name: (string-ascii 100),
    contact: (string-ascii 100),
    medications-supplied: (list 10 (string-ascii 100)),
    total-orders: uint,
    active: bool,
    registered-at: uint
  }
)

;; Kit lookup by identifier
(define-map kit-by-identifier
  { identifier: (string-ascii 50) }
  { kit-id: uint }
)

;; Kit statistics
(define-map kit-statistics
  { kit-id: uint }
  {
    total-uses: uint,
    total-medications: uint,
    total-replacements: uint,
    last-restocked: uint,
    average-time-between-uses: uint
  }
)

;; Public Functions

;; Register a new RSI kit
(define-public (register-kit (identifier (string-ascii 50)) (location (string-ascii 100)) (description (string-ascii 200)))
  (let
    (
      (new-kit-id (+ (var-get kit-id-nonce) u1))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set kits
      { kit-id: new-kit-id }
      {
        identifier: identifier,
        location: location,
        description: description,
        status: STATUS_READY,
        medication-count: u0,
        expired-count: u0,
        last-check: current-time,
        last-used: u0,
        total-uses: u0,
        created-at: current-time,
        updated-at: current-time
      }
    )
    
    (map-set kit-by-identifier
      { identifier: identifier }
      { kit-id: new-kit-id }
    )
    
    (map-set kit-statistics
      { kit-id: new-kit-id }
      {
        total-uses: u0,
        total-medications: u0,
        total-replacements: u0,
        last-restocked: current-time,
        average-time-between-uses: u0
      }
    )
    
    (var-set kit-id-nonce new-kit-id)
    (ok new-kit-id)
  )
)

;; Add medication to kit
(define-public (add-medication (kit-id uint) (name (string-ascii 100)) (quantity uint) (expiration-date uint) (lot-number (string-ascii 50)) (description (string-ascii 200)))
  (let
    (
      (new-medication-id (+ (var-get medication-id-nonce) u1))
      (current-time block-height)
      (kit (unwrap! (map-get? kits { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
      (stats (unwrap! (map-get? kit-statistics { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
      (is-expired (< expiration-date current-time))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> quantity u0) ERR_INVALID_QUANTITY)
    
    (map-set medications
      { medication-id: new-medication-id }
      {
        kit-id: kit-id,
        name: name,
        quantity: quantity,
        expiration-date: expiration-date,
        lot-number: lot-number,
        description: description,
        is-expired: is-expired,
        added-at: current-time,
        updated-at: current-time
      }
    )
    
    (map-set kits
      { kit-id: kit-id }
      (merge kit {
        medication-count: (+ (get medication-count kit) u1),
        expired-count: (if is-expired (+ (get expired-count kit) u1) (get expired-count kit)),
        status: (if is-expired STATUS_EXPIRED_ITEMS (get status kit)),
        updated-at: current-time
      })
    )
    
    (map-set kit-statistics
      { kit-id: kit-id }
      (merge stats {
        total-medications: (+ (get total-medications stats) u1)
      })
    )
    
    (var-set medication-id-nonce new-medication-id)
    (ok new-medication-id)
  )
)

;; Log kit usage
(define-public (log-usage (kit-id uint) (reason (string-ascii 500)) (successful bool) (medications-used uint) (notes (string-ascii 500)))
  (let
    (
      (new-usage-id (+ (var-get usage-id-nonce) u1))
      (current-time block-height)
      (kit (unwrap! (map-get? kits { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
      (stats (unwrap! (map-get? kit-statistics { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
    )
    
    (map-set usage-logs
      { usage-id: new-usage-id }
      {
        kit-id: kit-id,
        used-by: tx-sender,
        reason: reason,
        successful: successful,
        medications-used: medications-used,
        notes: notes,
        usage-date: current-time
      }
    )
    
    (map-set kits
      { kit-id: kit-id }
      (merge kit {
        status: STATUS_NEEDS_RESTOCKING,
        last-used: current-time,
        total-uses: (+ (get total-uses kit) u1),
        updated-at: current-time
      })
    )
    
    (map-set kit-statistics
      { kit-id: kit-id }
      (merge stats {
        total-uses: (+ (get total-uses stats) u1)
      })
    )
    
    (var-set usage-id-nonce new-usage-id)
    (var-set total-kit-deployments (+ (var-get total-kit-deployments) u1))
    (ok new-usage-id)
  )
)

;; Submit replacement request
(define-public (submit-replacement-request (kit-id uint) (medication-name (string-ascii 100)) (quantity uint) (reason (string-ascii 200)) (priority bool))
  (let
    (
      (new-replacement-id (+ (var-get replacement-id-nonce) u1))
      (current-time block-height)
      (kit (unwrap! (map-get? kits { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
    )
    (asserts! (> quantity u0) ERR_INVALID_QUANTITY)
    
    (map-set replacement-requests
      { replacement-id: new-replacement-id }
      {
        kit-id: kit-id,
        medication-name: medication-name,
        quantity: quantity,
        reason: reason,
        status: REPLACEMENT_PENDING,
        priority: priority,
        assigned-supplier: none,
        requested-by: tx-sender,
        requested-at: current-time,
        completed-at: u0
      }
    )
    
    (var-set replacement-id-nonce new-replacement-id)
    (ok new-replacement-id)
  )
)

;; Register supplier
(define-public (register-supplier (name (string-ascii 100)) (contact (string-ascii 100)) (medications-supplied (list 10 (string-ascii 100))))
  (let
    (
      (new-supplier-id (+ (var-get supplier-id-nonce) u1))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set suppliers
      { supplier-id: new-supplier-id }
      {
        name: name,
        contact: contact,
        medications-supplied: medications-supplied,
        total-orders: u0,
        active: true,
        registered-at: current-time
      }
    )
    
    (var-set supplier-id-nonce new-supplier-id)
    (ok new-supplier-id)
  )
)

;; Assign replacement to supplier
(define-public (assign-replacement (replacement-id uint) (supplier-id uint))
  (let
    (
      (replacement (unwrap! (map-get? replacement-requests { replacement-id: replacement-id }) ERR_REPLACEMENT_NOT_FOUND))
      (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (get active supplier) ERR_SUPPLIER_NOT_FOUND)
    
    (map-set replacement-requests
      { replacement-id: replacement-id }
      (merge replacement {
        assigned-supplier: (some supplier-id),
        status: REPLACEMENT_ORDERED
      })
    )
    
    (map-set suppliers
      { supplier-id: supplier-id }
      (merge supplier {
        total-orders: (+ (get total-orders supplier) u1)
      })
    )
    
    (ok true)
  )
)

;; Complete replacement
(define-public (complete-replacement (replacement-id uint))
  (let
    (
      (replacement (unwrap! (map-get? replacement-requests { replacement-id: replacement-id }) ERR_REPLACEMENT_NOT_FOUND))
      (kit (unwrap! (map-get? kits { kit-id: (get kit-id replacement) }) ERR_KIT_NOT_FOUND))
      (stats (unwrap! (map-get? kit-statistics { kit-id: (get kit-id replacement) }) ERR_KIT_NOT_FOUND))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set replacement-requests
      { replacement-id: replacement-id }
      (merge replacement {
        status: REPLACEMENT_COMPLETED,
        completed-at: current-time
      })
    )
    
    (map-set kits
      { kit-id: (get kit-id replacement) }
      (merge kit {
        status: STATUS_READY,
        updated-at: current-time
      })
    )
    
    (map-set kit-statistics
      { kit-id: (get kit-id replacement) }
      (merge stats {
        total-replacements: (+ (get total-replacements stats) u1),
        last-restocked: current-time
      })
    )
    
    (ok true)
  )
)

;; Update kit status
(define-public (update-kit-status (kit-id uint) (new-status uint))
  (let
    (
      (kit (unwrap! (map-get? kits { kit-id: kit-id }) ERR_KIT_NOT_FOUND))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-status STATUS_MAINTENANCE) ERR_INVALID_STATUS)
    (asserts! (>= new-status STATUS_READY) ERR_INVALID_STATUS)
    
    (map-set kits
      { kit-id: kit-id }
      (merge kit {
        status: new-status,
        last-check: current-time,
        updated-at: current-time
      })
    )
    (ok true)
  )
)

;; Check and update expired medications
(define-public (check-expiration (medication-id uint))
  (let
    (
      (medication (unwrap! (map-get? medications { medication-id: medication-id }) ERR_MEDICATION_NOT_FOUND))
      (kit (unwrap! (map-get? kits { kit-id: (get kit-id medication) }) ERR_KIT_NOT_FOUND))
      (current-time block-height)
      (is-now-expired (< (get expiration-date medication) current-time))
      (was-expired (get is-expired medication))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (if (and is-now-expired (not was-expired))
      (begin
        (map-set medications
          { medication-id: medication-id }
          (merge medication {
            is-expired: true,
            updated-at: current-time
          })
        )
        (map-set kits
          { kit-id: (get kit-id medication) }
          (merge kit {
            expired-count: (+ (get expired-count kit) u1),
            status: STATUS_EXPIRED_ITEMS,
            updated-at: current-time
          })
        )
        (ok true)
      )
      (ok false)
    )
  )
)

;; Update medication quantity
(define-public (update-medication-quantity (medication-id uint) (new-quantity uint))
  (let
    (
      (medication (unwrap! (map-get? medications { medication-id: medication-id }) ERR_MEDICATION_NOT_FOUND))
      (current-time block-height)
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set medications
      { medication-id: medication-id }
      (merge medication {
        quantity: new-quantity,
        updated-at: current-time
      })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get kit details
(define-read-only (get-kit (kit-id uint))
  (ok (map-get? kits { kit-id: kit-id }))
)

;; Get kit by identifier
(define-read-only (get-kit-by-identifier (identifier (string-ascii 50)))
  (match (map-get? kit-by-identifier { identifier: identifier })
    lookup (ok (map-get? kits { kit-id: (get kit-id lookup) }))
    (ok none)
  )
)

;; Get medication details
(define-read-only (get-medication (medication-id uint))
  (ok (map-get? medications { medication-id: medication-id }))
)

;; Get usage log
(define-read-only (get-usage-log (usage-id uint))
  (ok (map-get? usage-logs { usage-id: usage-id }))
)

;; Get replacement request
(define-read-only (get-replacement-request (replacement-id uint))
  (ok (map-get? replacement-requests { replacement-id: replacement-id }))
)

;; Get supplier details
(define-read-only (get-supplier (supplier-id uint))
  (ok (map-get? suppliers { supplier-id: supplier-id }))
)

;; Get kit statistics
(define-read-only (get-kit-statistics (kit-id uint))
  (ok (map-get? kit-statistics { kit-id: kit-id }))
)

;; Get total kit deployments
(define-read-only (get-total-deployments)
  (ok (var-get total-kit-deployments))
)

;; Get kit count
(define-read-only (get-kit-count)
  (ok (var-get kit-id-nonce))
)

;; Get medication count
(define-read-only (get-medication-count)
  (ok (var-get medication-id-nonce))
)

;; Get usage count
(define-read-only (get-usage-count)
  (ok (var-get usage-id-nonce))
)

;; Get replacement count
(define-read-only (get-replacement-count)
  (ok (var-get replacement-id-nonce))
)

;; Get supplier count
(define-read-only (get-supplier-count)
  (ok (var-get supplier-id-nonce))
)

;; Check if medication is expiring soon
(define-read-only (is-expiring-soon (medication-id uint))
  (match (map-get? medications { medication-id: medication-id })
    medication
      (ok (< (- (get expiration-date medication) block-height) EXPIRATION_WARNING_THRESHOLD))
    (ok false)
  )
)

