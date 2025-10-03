;; Batch Registry Smart Contract
;; Records food batch origins and safety certifications on the blockchain
;; Provides immutable tracking of food production metadata and certifications

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-BATCH-EXISTS (err u101))
(define-constant ERR-BATCH-NOT-FOUND (err u102))
(define-constant ERR-INVALID-CERTIFICATION (err u103))
(define-constant ERR-INVALID-STATUS (err u104))
(define-constant ERR-INSUFFICIENT-DATA (err u105))

;; Contract owner and authorization
(define-constant CONTRACT-OWNER tx-sender)

;; Data variables for system configuration
(define-data-var next-batch-id uint u1)
(define-data-var total-batches uint u0)
(define-data-var system-active bool true)

;; Batch status enumeration
(define-constant STATUS-CREATED u1)
(define-constant STATUS-IN-PRODUCTION u2)
(define-constant STATUS-QUALITY-CHECKED u3)
(define-constant STATUS-CERTIFIED u4)
(define-constant STATUS-SHIPPED u5)
(define-constant STATUS-RECALLED u6)

;; Certification levels
(define-constant CERT-ORGANIC u1)
(define-constant CERT-HALAL u2)
(define-constant CERT-KOSHER u3)
(define-constant CERT-FAIR-TRADE u4)
(define-constant CERT-NON-GMO u5)
(define-constant CERT-GLUTEN-FREE u6)

;; Data structure for batch information
(define-map batch-registry
  uint ;; batch-id
  {
    producer: principal,
    product-name: (string-ascii 100),
    origin-location: (string-ascii 150),
    production-date: uint,
    expiry-date: uint,
    quantity: uint,
    unit: (string-ascii 20),
    status: uint,
    certifications: (list 10 uint),
    metadata: (optional (string-ascii 500)),
    created-at: uint,
    updated-at: uint
  }
)

;; Mapping for batch certifications with details
(define-map batch-certifications
  { batch-id: uint, cert-type: uint }
  {
    certified-by: principal,
    certification-date: uint,
    valid-until: uint,
    certificate-hash: (string-ascii 64),
    verified: bool
  }
)

;; Producer authorization mapping
(define-map authorized-producers
  principal ;; producer address
  {
    company-name: (string-ascii 100),
    license-number: (string-ascii 50),
    authorized-at: uint,
    active: bool
  }
)

;; Batch ownership tracking
(define-map producer-batches
  principal ;; producer address
  (list 1000 uint) ;; list of batch IDs
)

;; Events for external monitoring
(define-map batch-events
  { batch-id: uint, event-id: uint }
  {
    event-type: (string-ascii 50),
    timestamp: uint,
    actor: principal,
    details: (optional (string-ascii 200))
  }
)

;; Public function to register a new food batch
(define-public (register-batch 
    (product-name (string-ascii 100))
    (origin-location (string-ascii 150))
    (production-date uint)
    (expiry-date uint)
    (quantity uint)
    (unit (string-ascii 20))
    (certifications (list 10 uint))
    (metadata (optional (string-ascii 500))))
  (let (
    (batch-id (var-get next-batch-id))
    (producer tx-sender)
  )
    ;; Check if system is active
    (asserts! (var-get system-active) ERR-UNAUTHORIZED)
    ;; Check if producer is authorized
    (asserts! (is-authorized-producer producer) ERR-UNAUTHORIZED)
    ;; Validate input data
    (asserts! (and (> (len product-name) u0) (> quantity u0)) ERR-INSUFFICIENT-DATA)
    (asserts! (< production-date expiry-date) ERR-INSUFFICIENT-DATA)
    
    ;; Create batch record
    (map-set batch-registry batch-id {
      producer: producer,
      product-name: product-name,
      origin-location: origin-location,
      production-date: production-date,
      expiry-date: expiry-date,
      quantity: quantity,
      unit: unit,
      status: STATUS-CREATED,
      certifications: certifications,
      metadata: metadata,
      created-at: stacks-block-height,
      updated-at: stacks-block-height
    })
    
    ;; Update producer's batch list
    (update-producer-batches producer batch-id)
    
    ;; Update system counters
    (var-set next-batch-id (+ batch-id u1))
    (var-set total-batches (+ (var-get total-batches) u1))
    
    ;; Log batch creation event
    (log-batch-event batch-id "BATCH_CREATED" (some "New batch registered in system"))
    
    (ok batch-id)
  )
)

;; Public function to update batch status
(define-public (update-batch-status (batch-id uint) (new-status uint) (notes (optional (string-ascii 200))))
  (let (
    (batch-data (unwrap! (map-get? batch-registry batch-id) ERR-BATCH-NOT-FOUND))
  )
    ;; Check authorization (producer or contract owner)
    (asserts! (or (is-eq tx-sender (get producer batch-data))
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    ;; Validate status
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    
    ;; Update batch status
    (map-set batch-registry batch-id 
      (merge batch-data {
        status: new-status,
        updated-at: stacks-block-height
      })
    )
    
    ;; Log status update event
    (log-batch-event batch-id "STATUS_UPDATED" notes)
    
    (ok true)
  )
)

;; Public function to add certification to a batch
(define-public (add-certification 
    (batch-id uint) 
    (cert-type uint)
    (valid-until uint)
    (certificate-hash (string-ascii 64)))
  (let (
    (batch-data (unwrap! (map-get? batch-registry batch-id) ERR-BATCH-NOT-FOUND))
    (certifier tx-sender)
  )
    ;; Check if batch exists and certifier is authorized
    (asserts! (or (is-eq certifier (get producer batch-data))
                  (is-eq certifier CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    ;; Validate certification type
    (asserts! (is-valid-certification cert-type) ERR-INVALID-CERTIFICATION)
    
    ;; Add certification record
    (map-set batch-certifications 
      { batch-id: batch-id, cert-type: cert-type }
      {
        certified-by: certifier,
        certification-date: stacks-block-height,
        valid-until: valid-until,
        certificate-hash: certificate-hash,
        verified: true
      }
    )
    
    ;; Log certification event
    (log-batch-event batch-id "CERTIFICATION_ADDED" (some certificate-hash))
    
    (ok true)
  )
)

;; Public function to authorize a producer
(define-public (authorize-producer 
    (producer principal)
    (company-name (string-ascii 100))
    (license-number (string-ascii 50)))
  (begin
    ;; Only contract owner can authorize producers
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set authorized-producers producer {
      company-name: company-name,
      license-number: license-number,
      authorized-at: stacks-block-height,
      active: true
    })
    
    (ok true)
  )
)

;; Read-only function to get batch information
(define-read-only (get-batch-info (batch-id uint))
  (map-get? batch-registry batch-id)
)

;; Read-only function to get batch certification
(define-read-only (get-batch-certification (batch-id uint) (cert-type uint))
  (map-get? batch-certifications { batch-id: batch-id, cert-type: cert-type })
)

;; Read-only function to check if producer is authorized
(define-read-only (is-authorized-producer (producer principal))
  (match (map-get? authorized-producers producer)
    producer-data (get active producer-data)
    false
  )
)

;; Read-only function to get producer batches
(define-read-only (get-producer-batches (producer principal))
  (default-to (list) (map-get? producer-batches producer))
)

;; Read-only function to get system stats
(define-read-only (get-system-stats)
  {
    total-batches: (var-get total-batches),
    next-batch-id: (var-get next-batch-id),
    system-active: (var-get system-active),
    contract-owner: CONTRACT-OWNER
  }
)

;; Read-only function to verify batch authenticity
(define-read-only (verify-batch (batch-id uint))
  (match (map-get? batch-registry batch-id)
    batch-data {
      exists: true,
      producer: (get producer batch-data),
      status: (get status batch-data),
      created-at: (get created-at batch-data)
    }
    { exists: false, producer: CONTRACT-OWNER, status: u0, created-at: u0 }
  )
)

;; Private function to validate batch status
(define-private (is-valid-status (status uint))
  (or (is-eq status STATUS-CREATED)
      (is-eq status STATUS-IN-PRODUCTION)
      (is-eq status STATUS-QUALITY-CHECKED)
      (is-eq status STATUS-CERTIFIED)
      (is-eq status STATUS-SHIPPED)
      (is-eq status STATUS-RECALLED))
)

;; Private function to validate certification type
(define-private (is-valid-certification (cert-type uint))
  (or (is-eq cert-type CERT-ORGANIC)
      (is-eq cert-type CERT-HALAL)
      (is-eq cert-type CERT-KOSHER)
      (is-eq cert-type CERT-FAIR-TRADE)
      (is-eq cert-type CERT-NON-GMO)
      (is-eq cert-type CERT-GLUTEN-FREE))
)

;; Private function to update producer batches list
(define-private (update-producer-batches (producer principal) (batch-id uint))
  (let (
    (current-batches (default-to (list) (map-get? producer-batches producer)))
  )
    (map-set producer-batches producer (unwrap-panic (as-max-len? (append current-batches batch-id) u1000)))
  )
)

;; Private function to log batch events
(define-private (log-batch-event (batch-id uint) (event-type (string-ascii 50)) (details (optional (string-ascii 200))))
  (let (
    (event-id stacks-block-height) ;; Use block height as simple event ID
  )
    (map-set batch-events
      { batch-id: batch-id, event-id: event-id }
      {
        event-type: event-type,
        timestamp: stacks-block-height,
        actor: tx-sender,
        details: details
      }
    )
  )
)

