;; Inspection Records Smart Contract
;; Logs inspection results and compliance data for food safety tracking
;; Provides immutable records of quality assurance and regulatory compliance

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-INSPECTION-NOT-FOUND (err u201))
(define-constant ERR-INVALID-SCORE (err u202))
(define-constant ERR-INVALID-STATUS (err u203))
(define-constant ERR-INSPECTOR-NOT-AUTHORIZED (err u204))
(define-constant ERR-BATCH-NOT-FOUND (err u205))
(define-constant ERR-INSUFFICIENT-DATA (err u206))

;; Contract owner and system constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-INSPECTION-SCORE u100)
(define-constant MIN-PASSING-SCORE u70)

;; Data variables for system management
(define-data-var next-inspection-id uint u1)
(define-data-var total-inspections uint u0)
(define-data-var system-active bool true)
(define-data-var inspection-fee uint u1000) ;; Fee in micro-STX

;; Inspection status enumeration
(define-constant STATUS-SCHEDULED u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-FAILED u4)
(define-constant STATUS-APPEALED u5)
(define-constant STATUS-CANCELLED u6)

;; Inspection types
(define-constant TYPE-SAFETY u1)
(define-constant TYPE-QUALITY u2)
(define-constant TYPE-COMPLIANCE u3)
(define-constant TYPE-CONTAMINATION u4)
(define-constant TYPE-CERTIFICATION u5)
(define-constant TYPE-RANDOM u6)

;; Risk levels
(define-constant RISK-LOW u1)
(define-constant RISK-MEDIUM u2)
(define-constant RISK-HIGH u3)
(define-constant RISK-CRITICAL u4)

;; Main inspection records mapping
(define-map inspection-records
  uint ;; inspection-id
  {
    batch-id: uint,
    inspector: principal,
    inspection-type: uint,
    scheduled-date: uint,
    completed-date: (optional uint),
    status: uint,
    overall-score: (optional uint),
    risk-level: uint,
    findings: (optional (string-ascii 1000)),
    recommendations: (optional (string-ascii 1000)),
    compliance-status: bool,
    follow-up-required: bool,
    metadata: (optional (string-ascii 500)),
    created-at: uint,
    updated-at: uint
  }
)

;; Inspection criteria scores mapping
(define-map inspection-scores
  { inspection-id: uint, criteria: (string-ascii 50) }
  {
    score: uint,
    max-score: uint,
    notes: (optional (string-ascii 200)),
    inspector: principal,
    recorded-at: uint
  }
)

;; Authorized inspectors mapping
(define-map authorized-inspectors
  principal ;; inspector address
  {
    name: (string-ascii 100),
    license-id: (string-ascii 50),
    specializations: (list 10 uint),
    authorized-at: uint,
    active: bool,
    inspection-count: uint
  }
)

;; Inspector-batch assignments
(define-map inspector-assignments
  principal ;; inspector address
  (list 500 uint) ;; list of inspection IDs
)

;; Batch inspection history
(define-map batch-inspections
  uint ;; batch-id
  (list 100 uint) ;; list of inspection IDs
)

;; Compliance violations mapping
(define-map compliance-violations
  { inspection-id: uint, violation-id: uint }
  {
    violation-type: (string-ascii 100),
    severity: uint,
    description: (string-ascii 500),
    corrective-action: (optional (string-ascii 300)),
    deadline: (optional uint),
    resolved: bool,
    resolved-at: (optional uint)
  }
)

;; Public function to schedule an inspection
(define-public (schedule-inspection
    (batch-id uint)
    (inspector principal)
    (inspection-type uint)
    (scheduled-date uint)
    (metadata (optional (string-ascii 500))))
  (let (
    (inspection-id (var-get next-inspection-id))
  )
    ;; Check system status and authorization
    (asserts! (var-get system-active) ERR-UNAUTHORIZED)
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-authorized-inspector tx-sender)) ERR-UNAUTHORIZED)
    ;; Validate inspector authorization
    (asserts! (is-authorized-inspector inspector) ERR-INSPECTOR-NOT-AUTHORIZED)
    ;; Validate inspection type
    (asserts! (is-valid-inspection-type inspection-type) ERR-INVALID-STATUS)
    ;; Validate scheduled date
    (asserts! (> scheduled-date stacks-block-height) ERR-INSUFFICIENT-DATA)
    
    ;; Create inspection record
    (map-set inspection-records inspection-id {
      batch-id: batch-id,
      inspector: inspector,
      inspection-type: inspection-type,
      scheduled-date: scheduled-date,
      completed-date: none,
      status: STATUS-SCHEDULED,
      overall-score: none,
      risk-level: RISK-LOW,
      findings: none,
      recommendations: none,
      compliance-status: true,
      follow-up-required: false,
      metadata: metadata,
      created-at: stacks-block-height,
      updated-at: stacks-block-height
    })
    
    ;; Update inspector assignments
    (update-inspector-assignments inspector inspection-id)
    
    ;; Update batch inspection history
    (update-batch-inspections batch-id inspection-id)
    
    ;; Update system counters
    (var-set next-inspection-id (+ inspection-id u1))
    (var-set total-inspections (+ (var-get total-inspections) u1))
    
    (ok inspection-id)
  )
)

;; Public function to complete an inspection
(define-public (complete-inspection
    (inspection-id uint)
    (overall-score uint)
    (risk-level uint)
    (compliance-status bool)
    (findings (optional (string-ascii 1000)))
    (recommendations (optional (string-ascii 1000)))
    (follow-up-required bool))
  (let (
    (inspection-data (unwrap! (map-get? inspection-records inspection-id) ERR-INSPECTION-NOT-FOUND))
  )
    ;; Check authorization (inspector or contract owner)
    (asserts! (or (is-eq tx-sender (get inspector inspection-data))
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    ;; Validate scores and status
    (asserts! (<= overall-score MAX-INSPECTION-SCORE) ERR-INVALID-SCORE)
    (asserts! (is-valid-risk-level risk-level) ERR-INVALID-STATUS)
    ;; Check current status
    (asserts! (is-eq (get status inspection-data) STATUS-SCHEDULED) ERR-INVALID-STATUS)
    
    ;; Determine final status based on score and compliance
    (let (
      (final-status (if (and compliance-status (>= overall-score MIN-PASSING-SCORE))
                       STATUS-COMPLETED
                       STATUS-FAILED))
    )
      ;; Update inspection record
      (map-set inspection-records inspection-id 
        (merge inspection-data {
          completed-date: (some stacks-block-height),
          status: final-status,
          overall-score: (some overall-score),
          risk-level: risk-level,
          findings: findings,
          recommendations: recommendations,
          compliance-status: compliance-status,
          follow-up-required: follow-up-required,
          updated-at: stacks-block-height
        })
      )
      
      ;; Update inspector stats
      (update-inspector-stats (get inspector inspection-data))
      
      (ok true)
    )
  )
)

;; Public function to add inspection scores for specific criteria
(define-public (add-inspection-score
    (inspection-id uint)
    (criteria (string-ascii 50))
    (score uint)
    (max-score uint)
    (notes (optional (string-ascii 200))))
  (let (
    (inspection-data (unwrap! (map-get? inspection-records inspection-id) ERR-INSPECTION-NOT-FOUND))
  )
    ;; Check authorization
    (asserts! (or (is-eq tx-sender (get inspector inspection-data))
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    ;; Validate scores
    (asserts! (<= score max-score) ERR-INVALID-SCORE)
    (asserts! (> max-score u0) ERR-INVALID-SCORE)
    
    ;; Add score record
    (map-set inspection-scores
      { inspection-id: inspection-id, criteria: criteria }
      {
        score: score,
        max-score: max-score,
        notes: notes,
        inspector: tx-sender,
        recorded-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Public function to record a compliance violation
(define-public (record-violation
    (inspection-id uint)
    (violation-id uint)
    (violation-type (string-ascii 100))
    (severity uint)
    (description (string-ascii 500))
    (corrective-action (optional (string-ascii 300)))
    (deadline (optional uint)))
  (let (
    (inspection-data (unwrap! (map-get? inspection-records inspection-id) ERR-INSPECTION-NOT-FOUND))
  )
    ;; Check authorization
    (asserts! (or (is-eq tx-sender (get inspector inspection-data))
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    ;; Validate severity
    (asserts! (is-valid-risk-level severity) ERR-INVALID-STATUS)
    
    ;; Record violation
    (map-set compliance-violations
      { inspection-id: inspection-id, violation-id: violation-id }
      {
        violation-type: violation-type,
        severity: severity,
        description: description,
        corrective-action: corrective-action,
        deadline: deadline,
        resolved: false,
        resolved-at: none
      }
    )
    
    (ok true)
  )
)

;; Public function to authorize an inspector
(define-public (authorize-inspector
    (inspector principal)
    (name (string-ascii 100))
    (license-id (string-ascii 50))
    (specializations (list 10 uint)))
  (begin
    ;; Only contract owner can authorize inspectors
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set authorized-inspectors inspector {
      name: name,
      license-id: license-id,
      specializations: specializations,
      authorized-at: stacks-block-height,
      active: true,
      inspection-count: u0
    })
    
    (ok true)
  )
)

;; Read-only function to get inspection record
(define-read-only (get-inspection-record (inspection-id uint))
  (map-get? inspection-records inspection-id)
)

;; Read-only function to get inspection score for criteria
(define-read-only (get-inspection-score (inspection-id uint) (criteria (string-ascii 50)))
  (map-get? inspection-scores { inspection-id: inspection-id, criteria: criteria })
)

;; Read-only function to check if inspector is authorized
(define-read-only (is-authorized-inspector (inspector principal))
  (match (map-get? authorized-inspectors inspector)
    inspector-data (get active inspector-data)
    false
  )
)

;; Read-only function to get batch inspection history
(define-read-only (get-batch-inspection-history (batch-id uint))
  (default-to (list) (map-get? batch-inspections batch-id))
)

;; Read-only function to get inspector assignments
(define-read-only (get-inspector-assignments (inspector principal))
  (default-to (list) (map-get? inspector-assignments inspector))
)

;; Read-only function to get violation details
(define-read-only (get-violation (inspection-id uint) (violation-id uint))
  (map-get? compliance-violations { inspection-id: inspection-id, violation-id: violation-id })
)

;; Read-only function to get system statistics
(define-read-only (get-system-stats)
  {
    total-inspections: (var-get total-inspections),
    next-inspection-id: (var-get next-inspection-id),
    system-active: (var-get system-active),
    inspection-fee: (var-get inspection-fee),
    contract-owner: CONTRACT-OWNER
  }
)

;; Read-only function to validate inspection results
(define-read-only (validate-inspection (inspection-id uint))
  (match (map-get? inspection-records inspection-id)
    inspection-data {
      exists: true,
      passed: (and (get compliance-status inspection-data)
                   (match (get overall-score inspection-data)
                     score (>= score MIN-PASSING-SCORE)
                     false)),
      risk-level: (get risk-level inspection-data),
      status: (get status inspection-data)
    }
    { exists: false, passed: false, risk-level: u0, status: u0 }
  )
)

;; Private function to validate inspection type
(define-private (is-valid-inspection-type (inspection-type uint))
  (or (is-eq inspection-type TYPE-SAFETY)
      (is-eq inspection-type TYPE-QUALITY)
      (is-eq inspection-type TYPE-COMPLIANCE)
      (is-eq inspection-type TYPE-CONTAMINATION)
      (is-eq inspection-type TYPE-CERTIFICATION)
      (is-eq inspection-type TYPE-RANDOM))
)

;; Private function to validate risk level
(define-private (is-valid-risk-level (risk-level uint))
  (or (is-eq risk-level RISK-LOW)
      (is-eq risk-level RISK-MEDIUM)
      (is-eq risk-level RISK-HIGH)
      (is-eq risk-level RISK-CRITICAL))
)

;; Private function to update inspector assignments
(define-private (update-inspector-assignments (inspector principal) (inspection-id uint))
  (let (
    (current-assignments (default-to (list) (map-get? inspector-assignments inspector)))
  )
    (map-set inspector-assignments inspector 
      (unwrap-panic (as-max-len? (append current-assignments inspection-id) u500)))
  )
)

;; Private function to update batch inspections
(define-private (update-batch-inspections (batch-id uint) (inspection-id uint))
  (let (
    (current-inspections (default-to (list) (map-get? batch-inspections batch-id)))
  )
    (map-set batch-inspections batch-id 
      (unwrap-panic (as-max-len? (append current-inspections inspection-id) u100)))
  )
)

;; Private function to update inspector statistics
(define-private (update-inspector-stats (inspector principal))
  (match (map-get? authorized-inspectors inspector)
    inspector-data 
      (map-set authorized-inspectors inspector 
        (merge inspector-data {
          inspection-count: (+ (get inspection-count inspector-data) u1)
        }))
    false
  )
)

