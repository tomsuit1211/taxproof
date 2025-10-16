;; title: TaxProof Verification Contract
;; version: 1.0.0
;; summary: Handles tax payment verification, fraud detection, and audit trail
;; description: Supporting contract for additional verification and validation features

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_PARAMETERS (err u400))
(define-constant ERR_VERIFICATION_FAILED (err u406))
(define-constant ERR_SUSPICIOUS_ACTIVITY (err u407))
(define-constant ERR_AUDIT_LOCKED (err u408))
(define-constant ERR_INSUFFICIENT_PRIVILEGES (err u411))

;; Verification status constants
(define-constant VERIFICATION_PENDING "pending")
(define-constant VERIFICATION_APPROVED "approved")
(define-constant VERIFICATION_REJECTED "rejected")
(define-constant VERIFICATION_UNDER_REVIEW "under-review")
(define-constant VERIFICATION_FLAGGED "flagged")

;; Audit levels
(define-constant AUDIT_LEVEL_BASIC u1)
(define-constant AUDIT_LEVEL_STANDARD u2)
(define-constant AUDIT_LEVEL_COMPREHENSIVE u3)
(define-constant AUDIT_LEVEL_FORENSIC u4)

;; Contract owner and admin roles
(define-constant CONTRACT_OWNER tx-sender)
(define-data-var total-verifications uint u0)
(define-data-var total-flagged-activities uint u0)
(define-data-var total-audits uint u0)
(define-data-var verification-enabled bool true)

;; Verification records
(define-map verification-records
  uint
  {
    verification-id: uint,
    receipt-id: uint,
    verifier: principal,
    verification-status: (string-ascii 20),
    verification-date: uint,
    verification-notes: (string-ascii 500),
    confidence-score: uint,
    risk-level: uint
  }
)

;; Auditor permissions and roles
(define-map authorized-auditors
  principal
  {
    auditor-id: principal,
    authorization-level: uint,
    specialization: (string-ascii 100),
    registration-date: uint,
    total-audits-performed: uint,
    is-active: bool
  }
)

;; Suspicious activity logs
(define-map suspicious-activities
  uint
  {
    activity-id: uint,
    reporter: principal,
    subject-taxpayer: principal,
    activity-type: (string-ascii 100),
    description: (string-ascii 500),
    severity-level: uint,
    report-date: uint,
    status: (string-ascii 20),
    investigation-status: (string-ascii 50)
  }
)

;; Audit trail records
(define-map audit-trails
  uint
  {
    audit-id: uint,
    auditor: principal,
    target-entity: principal,
    audit-type: (string-ascii 50),
    audit-scope: (string-ascii 200),
    audit-date: uint,
    findings: (string-ascii 1000),
    recommendations: (string-ascii 1000),
    audit-status: (string-ascii 20)
  }
)

;; Verification history by receipt
(define-map receipt-verifications
  { receipt-id: uint, verification-index: uint }
  { verification-id: uint }
)

;; Risk assessment scores
(define-map risk-assessments
  principal
  {
    taxpayer: principal,
    risk-score: uint,
    last-assessment-date: uint,
    assessment-factors: (string-ascii 500),
    recommended-audit-level: uint
  }
)

;; Fraud detection patterns
(define-map fraud-patterns
  (string-ascii 100)
  {
    pattern-name: (string-ascii 100),
    pattern-description: (string-ascii 500),
    risk-weight: uint,
    detection-count: uint,
    is-active: bool
  }
)

;; Initialize fraud detection patterns
(map-set fraud-patterns "duplicate-payment" {
  pattern-name: "duplicate-payment",
  pattern-description: "Multiple payments with identical amounts and dates",
  risk-weight: u8,
  detection-count: u0,
  is-active: true
})

(map-set fraud-patterns "excessive-refunds" {
  pattern-name: "excessive-refunds",
  pattern-description: "Unusually high number of refund requests",
  risk-weight: u6,
  detection-count: u0,
  is-active: true
})

(map-set fraud-patterns "round-amount-pattern" {
  pattern-name: "round-amount-pattern",
  pattern-description: "Frequent payments with suspiciously round amounts",
  risk-weight: u4,
  detection-count: u0,
  is-active: true
})

;; Public Functions

;; Register an authorized auditor (contract owner only)
(define-public (register-auditor (auditor principal) 
                                (authorization-level uint) 
                                (specialization (string-ascii 100)))
  (let (
    (current-time burn-block-height)
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= authorization-level AUDIT_LEVEL_FORENSIC) ERR_INVALID_PARAMETERS)
    (asserts! (>= authorization-level AUDIT_LEVEL_BASIC) ERR_INVALID_PARAMETERS)
    (asserts! (is-none (map-get? authorized-auditors auditor)) ERR_ALREADY_EXISTS)
    
    (map-set authorized-auditors auditor {
      auditor-id: auditor,
      authorization-level: authorization-level,
      specialization: specialization,
      registration-date: current-time,
      total-audits-performed: u0,
      is-active: true
    })
    
    (ok true)
  )
)

;; Perform verification of a tax receipt
(define-public (verify-tax-receipt (receipt-id uint) 
                                  (verification-notes (string-ascii 500))
                                  (confidence-score uint)
                                  (risk-level uint))
  (let (
    (verification-id (+ (var-get total-verifications) u1))
    (current-time burn-block-height)
    (verifier tx-sender)
  )
    (asserts! (var-get verification-enabled) ERR_UNAUTHORIZED)
    (asserts! (<= confidence-score u10) ERR_INVALID_PARAMETERS)
    (asserts! (<= risk-level u10) ERR_INVALID_PARAMETERS)
    (asserts! (is-some (map-get? authorized-auditors verifier)) ERR_UNAUTHORIZED)
    
    ;; Determine verification status based on confidence score and risk level
    (let (
      (verification-status (if (and (>= confidence-score u7) (<= risk-level u3))
                             VERIFICATION_APPROVED
                             (if (or (< confidence-score u4) (> risk-level u7))
                               VERIFICATION_REJECTED
                               VERIFICATION_UNDER_REVIEW)))
    )
      ;; Store verification record
      (map-set verification-records verification-id {
        verification-id: verification-id,
        receipt-id: receipt-id,
        verifier: verifier,
        verification-status: verification-status,
        verification-date: current-time,
        verification-notes: verification-notes,
        confidence-score: confidence-score,
        risk-level: risk-level
      })
      
      ;; Update global counters
      (var-set total-verifications verification-id)
      
      ;; Update auditor statistics
      (match (map-get? authorized-auditors verifier)
        auditor-data (map-set authorized-auditors verifier
          (merge auditor-data { 
            total-audits-performed: (+ (get total-audits-performed auditor-data) u1) 
          }))
        false
      )
      
      (ok verification-id)
    )
  )
)

;; Flag suspicious activity
(define-public (flag-suspicious-activity (subject-taxpayer principal)
                                        (activity-type (string-ascii 100))
                                        (description (string-ascii 500))
                                        (severity-level uint))
  (let (
    (activity-id (+ (var-get total-flagged-activities) u1))
    (current-time burn-block-height)
    (reporter tx-sender)
  )
    (asserts! (is-some (map-get? authorized-auditors reporter)) ERR_UNAUTHORIZED)
    (asserts! (<= severity-level u5) ERR_INVALID_PARAMETERS)
    (asserts! (>= severity-level u1) ERR_INVALID_PARAMETERS)
    
    (map-set suspicious-activities activity-id {
      activity-id: activity-id,
      reporter: reporter,
      subject-taxpayer: subject-taxpayer,
      activity-type: activity-type,
      description: description,
      severity-level: severity-level,
      report-date: current-time,
      status: VERIFICATION_FLAGGED,
      investigation-status: "open"
    })
    
    (var-set total-flagged-activities activity-id)
    
    ;; Update risk assessment for the taxpayer
    (match (map-get? risk-assessments subject-taxpayer)
      existing-assessment
        (map-set risk-assessments subject-taxpayer
          (merge existing-assessment {
            risk-score: (+ (get risk-score existing-assessment) severity-level),
            last-assessment-date: current-time
          }))
      ;; Create new risk assessment
      (map-set risk-assessments subject-taxpayer {
        taxpayer: subject-taxpayer,
        risk-score: severity-level,
        last-assessment-date: current-time,
        assessment-factors: activity-type,
        recommended-audit-level: (if (>= severity-level u4) AUDIT_LEVEL_COMPREHENSIVE AUDIT_LEVEL_STANDARD)
      })
    )
    
    (ok activity-id)
  )
)

;; Conduct audit
(define-public (conduct-audit (target-entity principal)
                             (audit-type (string-ascii 50))
                             (audit-scope (string-ascii 200))
                             (findings (string-ascii 1000))
                             (recommendations (string-ascii 1000)))
  (let (
    (audit-id (+ (var-get total-audits) u1))
    (current-time burn-block-height)
    (auditor tx-sender)
    (auditor-data (unwrap! (map-get? authorized-auditors auditor) ERR_UNAUTHORIZED))
  )
    (asserts! (get is-active auditor-data) ERR_UNAUTHORIZED)
    (asserts! (>= (get authorization-level auditor-data) AUDIT_LEVEL_STANDARD) ERR_INSUFFICIENT_PRIVILEGES)
    
    (map-set audit-trails audit-id {
      audit-id: audit-id,
      auditor: auditor,
      target-entity: target-entity,
      audit-type: audit-type,
      audit-scope: audit-scope,
      audit-date: current-time,
      findings: findings,
      recommendations: recommendations,
      audit-status: "completed"
    })
    
    (var-set total-audits audit-id)
    
    (ok audit-id)
  )
)

;; Update investigation status for suspicious activity
(define-public (update-investigation-status (activity-id uint) (new-status (string-ascii 50)))
  (let (
    (activity-data (unwrap! (map-get? suspicious-activities activity-id) ERR_NOT_FOUND))
    (updater tx-sender)
  )
    (asserts! (is-some (map-get? authorized-auditors updater)) ERR_UNAUTHORIZED)
    
    (map-set suspicious-activities activity-id
      (merge activity-data { investigation-status: new-status })
    )
    
    (ok true)
  )
)

;; Add new fraud detection pattern (contract owner only)
(define-public (add-fraud-pattern (pattern-name (string-ascii 100))
                                 (pattern-description (string-ascii 500))
                                 (risk-weight uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= risk-weight u10) ERR_INVALID_PARAMETERS)
    
    (map-set fraud-patterns pattern-name {
      pattern-name: pattern-name,
      pattern-description: pattern-description,
      risk-weight: risk-weight,
      detection-count: u0,
      is-active: true
    })
    
    (ok true)
  )
)

;; Enable/disable verification system
(define-public (set-verification-enabled (enabled bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set verification-enabled enabled)
    (ok enabled)
  )
)

;; Read-only functions

;; Get verification record
(define-read-only (get-verification-record (verification-id uint))
  (map-get? verification-records verification-id)
)

;; Get auditor information
(define-read-only (get-auditor-info (auditor principal))
  (map-get? authorized-auditors auditor)
)

;; Get suspicious activity record
(define-read-only (get-suspicious-activity (activity-id uint))
  (map-get? suspicious-activities activity-id)
)

;; Get audit trail record
(define-read-only (get-audit-record (audit-id uint))
  (map-get? audit-trails audit-id)
)

;; Get risk assessment for taxpayer
(define-read-only (get-risk-assessment (taxpayer principal))
  (map-get? risk-assessments taxpayer)
)

;; Get fraud pattern information
(define-read-only (get-fraud-pattern (pattern-name (string-ascii 100)))
  (map-get? fraud-patterns pattern-name)
)

;; Check if auditor is authorized
(define-read-only (is-authorized-auditor (auditor principal))
  (match (map-get? authorized-auditors auditor)
    auditor-data (get is-active auditor-data)
    false
  )
)

;; Get verification statistics
(define-read-only (get-verification-stats)
  {
    total-verifications: (var-get total-verifications),
    total-flagged-activities: (var-get total-flagged-activities),
    total-audits: (var-get total-audits),
    verification-enabled: (var-get verification-enabled)
  }
)

;; Calculate risk score for taxpayer based on multiple factors
(define-read-only (calculate-risk-score (taxpayer principal))
  (match (map-get? risk-assessments taxpayer)
    risk-data (get risk-score risk-data)
    u0
  )
)

;; Get verification history for a receipt
(define-read-only (get-receipt-verification-history (receipt-id uint))
  ;; This would return a list of verification IDs for the receipt
  ;; For now, return the latest verification if exists
  (match (map-get? verification-records receipt-id)
    verification-data (some verification-data)
    none
  )
)

;; Check verification system status
(define-read-only (get-system-status)
  {
    verification-enabled: (var-get verification-enabled),
    total-verifications: (var-get total-verifications),
    total-flagged-activities: (var-get total-flagged-activities),
    total-audits: (var-get total-audits),
    contract-owner: CONTRACT_OWNER
  }
)
