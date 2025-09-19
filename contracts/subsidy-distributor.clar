;; Subsidy Distributor - Distribution Management Contract
;; Manages the distribution of fuel subsidies to eligible consumers
;; and handles eligibility verification and distribution programs

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-AMOUNT (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-NOT-ELIGIBLE (err u410))
(define-constant ERR-PROGRAM-INACTIVE (err u411))
(define-constant ERR-INSUFFICIENT-ALLOCATION (err u412))
(define-constant ERR-DISTRIBUTION-LIMIT-EXCEEDED (err u413))
(define-constant ERR-INVALID-CRITERIA (err u414))

;; Distribution limits and parameters
(define-constant MAX-MONTHLY-DISTRIBUTION u1000000) ;; 1 million tokens per month per consumer
(define-constant MIN-DISTRIBUTION-AMOUNT u100000) ;; Minimum 100 tokens per distribution
(define-constant DISTRIBUTION-COOLDOWN u144) ;; ~1 day cooldown between distributions

;; Data Variables
(define-data-var distribution-counter uint u0)
(define-data-var total-distributed uint u0)
(define-data-var active-programs uint u0)
(define-data-var verification-active bool true)

;; Data Maps

;; Distribution programs managed by government agencies
(define-map distribution-programs
  uint
  {
    program-name: (string-ascii 100),
    program-type: (string-ascii 50),
    managing-agency: principal,
    total-budget: uint,
    distributed-amount: uint,
    remaining-budget: uint,
    start-height: uint,
    end-height: uint,
    max-per-consumer: uint,
    eligibility-criteria: (string-ascii 300),
    is-active: bool,
    created-at: uint
  }
)

;; Consumer eligibility records
(define-map consumer-eligibility
  principal
  {
    is-eligible: bool,
    eligibility-type: (string-ascii 50),
    income-bracket: (string-ascii 30),
    vehicle-count: uint,
    location: (string-ascii 100),
    last-verification: uint,
    verification-expiry: uint,
    total-allocated: uint,
    monthly-limit: uint,
    verified-by: principal
  }
)

;; Distribution history tracking
(define-map distribution-history
  { program-id: uint, consumer: principal, distribution-id: uint }
  {
    amount: uint,
    distribution-date: uint,
    distribution-type: (string-ascii 30),
    processing-fee: uint,
    transaction-reference: (string-ascii 100),
    approved-by: principal,
    status: (string-ascii 20)
  }
)

;; Monthly distribution tracking
(define-map monthly-distributions
  { consumer: principal, month: uint, year: uint }
  {
    total-received: uint,
    distribution-count: uint,
    last-distribution: uint,
    remaining-monthly-limit: uint
  }
)

;; Government agency permissions
(define-map agency-permissions
  principal
  {
    is-authorized: bool,
    agency-name: (string-ascii 100),
    permission-level: uint,
    can-create-programs: bool,
    can-verify-consumers: bool,
    can-distribute: bool,
    authorized-by: principal,
    authorization-date: uint
  }
)

;; Verification documents
(define-map verification-documents
  { consumer: principal, document-type: (string-ascii 30) }
  {
    document-hash: (buff 32),
    upload-date: uint,
    verified: bool,
    verified-by: principal,
    verification-date: uint,
    expiry-date: uint,
    document-reference: (string-ascii 100)
  }
)

;; Station redemption tracking
(define-map station-redemptions
  { station: principal, period: uint }
  {
    total-redeemed: uint,
    transaction-count: uint,
    fuel-dispensed: uint,
    last-redemption: uint,
    settlement-status: (string-ascii 20)
  }
)

;; Distribution counters
(define-data-var program-counter uint u0)
(define-data-var verification-counter uint u0)

;; Public Functions

;; Authorize government agency
(define-public (authorize-agency 
    (agency principal) 
    (agency-name (string-ascii 100)) 
    (permission-level uint)
    (can-create bool)
    (can-verify bool)
    (can-distribute bool)
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? agency-permissions agency)) ERR-ALREADY-EXISTS)
    (map-set agency-permissions agency {
      is-authorized: true,
      agency-name: agency-name,
      permission-level: permission-level,
      can-create-programs: can-create,
      can-verify-consumers: can-verify,
      can-distribute: can-distribute,
      authorized-by: tx-sender,
      authorization-date: stacks-block-height
    })
    (print {action: "agency-authorized", agency: agency, name: agency-name, permissions: {create: can-create, verify: can-verify, distribute: can-distribute}})
    (ok true)
  )
)

;; Create distribution program
(define-public (create-distribution-program
    (program-name (string-ascii 100))
    (program-type (string-ascii 50))
    (total-budget uint)
    (duration uint)
    (max-per-consumer uint)
    (eligibility-criteria (string-ascii 300))
  )
  (let
    (
      (program-id (+ (var-get program-counter) u1))
      (agency-info (map-get? agency-permissions tx-sender))
    )
    (asserts! (is-some agency-info) ERR-UNAUTHORIZED)
    (asserts! (get is-authorized (unwrap! agency-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (get can-create-programs (unwrap! agency-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> total-budget u0) ERR-INVALID-AMOUNT)
    (asserts! (> duration u0) ERR-INVALID-AMOUNT)
    
    (map-set distribution-programs program-id {
      program-name: program-name,
      program-type: program-type,
      managing-agency: tx-sender,
      total-budget: total-budget,
      distributed-amount: u0,
      remaining-budget: total-budget,
      start-height: stacks-block-height,
      end-height: (+ stacks-block-height duration),
      max-per-consumer: max-per-consumer,
      eligibility-criteria: eligibility-criteria,
      is-active: true,
      created-at: stacks-block-height
    })
    
    (var-set program-counter program-id)
    (var-set active-programs (+ (var-get active-programs) u1))
    
    (print {action: "program-created", program-id: program-id, name: program-name, budget: total-budget, duration: duration})
    (ok program-id)
  )
)

;; Verify consumer eligibility
(define-public (verify-consumer-eligibility
    (consumer principal)
    (eligibility-type (string-ascii 50))
    (income-bracket (string-ascii 30))
    (vehicle-count uint)
    (location (string-ascii 100))
    (monthly-limit uint)
    (validity-period uint)
  )
  (let
    (
      (agency-info (map-get? agency-permissions tx-sender))
      (verification-id (+ (var-get verification-counter) u1))
    )
    (asserts! (var-get verification-active) ERR-UNAUTHORIZED)
    (asserts! (is-some agency-info) ERR-UNAUTHORIZED)
    (asserts! (get is-authorized (unwrap! agency-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (get can-verify-consumers (unwrap! agency-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> monthly-limit u0) ERR-INVALID-AMOUNT)
    (asserts! (<= monthly-limit MAX-MONTHLY-DISTRIBUTION) ERR-INVALID-AMOUNT)
    
    (map-set consumer-eligibility consumer {
      is-eligible: true,
      eligibility-type: eligibility-type,
      income-bracket: income-bracket,
      vehicle-count: vehicle-count,
      location: location,
      last-verification: stacks-block-height,
      verification-expiry: (+ stacks-block-height validity-period),
      total-allocated: u0,
      monthly-limit: monthly-limit,
      verified-by: tx-sender
    })
    
    (var-set verification-counter verification-id)
    
    (print {action: "consumer-verified", consumer: consumer, type: eligibility-type, limit: monthly-limit, verified-by: tx-sender})
    (ok verification-id)
  )
)

;; Distribute subsidies to consumer
(define-public (distribute-subsidy 
    (program-id uint)
    (consumer principal)
    (amount uint)
    (distribution-type (string-ascii 30))
    (transaction-reference (string-ascii 100))
  )
  (let
    (
      (program-info (unwrap! (map-get? distribution-programs program-id) ERR-NOT-FOUND))
      (consumer-info (unwrap! (map-get? consumer-eligibility consumer) ERR-NOT-ELIGIBLE))
      (agency-info (unwrap! (map-get? agency-permissions tx-sender) ERR-UNAUTHORIZED))
      (distribution-id (+ (var-get distribution-counter) u1))
      (current-month (mod stacks-block-height u4320)) ;; Approximate month
      (current-year (/ stacks-block-height u52560)) ;; Approximate year
    )
    (asserts! (get is-authorized agency-info) ERR-UNAUTHORIZED)
    (asserts! (get can-distribute agency-info) ERR-UNAUTHORIZED)
    (asserts! (get is-active program-info) ERR-PROGRAM-INACTIVE)
    (asserts! (get is-eligible consumer-info) ERR-NOT-ELIGIBLE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= amount MIN-DISTRIBUTION-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get max-per-consumer program-info)) ERR-DISTRIBUTION-LIMIT-EXCEEDED)
    (asserts! (>= (get remaining-budget program-info) amount) ERR-INSUFFICIENT-ALLOCATION)
    (asserts! (<= stacks-block-height (get end-height program-info)) ERR-PROGRAM-INACTIVE)
    (asserts! (>= stacks-block-height (get verification-expiry consumer-info)) ERR-NOT-ELIGIBLE)
    
    ;; Check monthly distribution limits
    (let ((monthly-data (default-to 
      {total-received: u0, distribution-count: u0, last-distribution: u0, remaining-monthly-limit: (get monthly-limit consumer-info)}
      (map-get? monthly-distributions { consumer: consumer, month: current-month, year: current-year }))))
      
      (asserts! (>= (get remaining-monthly-limit monthly-data) amount) ERR-DISTRIBUTION-LIMIT-EXCEEDED)
      
      ;; Update monthly tracking
      (map-set monthly-distributions { consumer: consumer, month: current-month, year: current-year } {
        total-received: (+ (get total-received monthly-data) amount),
        distribution-count: (+ (get distribution-count monthly-data) u1),
        last-distribution: stacks-block-height,
        remaining-monthly-limit: (- (get remaining-monthly-limit monthly-data) amount)
      })
    )
    
    ;; Record distribution
    (map-set distribution-history { program-id: program-id, consumer: consumer, distribution-id: distribution-id } {
      amount: amount,
      distribution-date: stacks-block-height,
      distribution-type: distribution-type,
      processing-fee: u0,
      transaction-reference: transaction-reference,
      approved-by: tx-sender,
      status: "completed"
    })
    
    ;; Update program budget
    (map-set distribution-programs program-id (merge program-info {
      distributed-amount: (+ (get distributed-amount program-info) amount),
      remaining-budget: (- (get remaining-budget program-info) amount)
    }))
    
    ;; Update consumer allocation
    (map-set consumer-eligibility consumer (merge consumer-info {
      total-allocated: (+ (get total-allocated consumer-info) amount)
    }))
    
    ;; Update counters
    (var-set distribution-counter distribution-id)
    (var-set total-distributed (+ (var-get total-distributed) amount))
    
    (print {action: "subsidy-distributed", program-id: program-id, consumer: consumer, amount: amount, distribution-id: distribution-id, type: distribution-type})
    (ok distribution-id)
  )
)

;; Bulk distribute subsidies
(define-public (bulk-distribute-subsidy
    (program-id uint)
    (consumers (list 50 principal))
    (amounts (list 50 uint))
    (distribution-type (string-ascii 30))
  )
  (let
    (
      (program-info (unwrap! (map-get? distribution-programs program-id) ERR-NOT-FOUND))
      (agency-info (unwrap! (map-get? agency-permissions tx-sender) ERR-UNAUTHORIZED))
    )
    (asserts! (get is-authorized agency-info) ERR-UNAUTHORIZED)
    (asserts! (get can-distribute agency-info) ERR-UNAUTHORIZED)
    (asserts! (get is-active program-info) ERR-PROGRAM-INACTIVE)
    (asserts! (is-eq (len consumers) (len amounts)) ERR-INVALID-AMOUNT)
    
    ;; Process each distribution (simplified for demonstration)
    (let ((total-amount (fold + amounts u0)))
      (asserts! (>= (get remaining-budget program-info) total-amount) ERR-INSUFFICIENT-ALLOCATION)
      
      ;; Update program budget
      (map-set distribution-programs program-id (merge program-info {
        distributed-amount: (+ (get distributed-amount program-info) total-amount),
        remaining-budget: (- (get remaining-budget program-info) total-amount)
      }))
      
      (var-set total-distributed (+ (var-get total-distributed) total-amount))
      
      (print {action: "bulk-distribution", program-id: program-id, consumer-count: (len consumers), total-amount: total-amount})
      (ok (len consumers))
    )
  )
)

;; Deactivate program
(define-public (deactivate-program (program-id uint))
  (let
    (
      (program-info (unwrap! (map-get? distribution-programs program-id) ERR-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-eq tx-sender (get managing-agency program-info))) ERR-UNAUTHORIZED)
    
    (map-set distribution-programs program-id (merge program-info { is-active: false }))
    (var-set active-programs (- (var-get active-programs) u1))
    
    (print {action: "program-deactivated", program-id: program-id})
    (ok true)
  )
)

;; Update consumer eligibility status
(define-public (update-consumer-status (consumer principal) (eligible bool))
  (let
    (
      (consumer-info (unwrap! (map-get? consumer-eligibility consumer) ERR-NOT-FOUND))
      (agency-info (unwrap! (map-get? agency-permissions tx-sender) ERR-UNAUTHORIZED))
    )
    (asserts! (get is-authorized agency-info) ERR-UNAUTHORIZED)
    (asserts! (get can-verify-consumers agency-info) ERR-UNAUTHORIZED)
    
    (map-set consumer-eligibility consumer (merge consumer-info { 
      is-eligible: eligible,
      last-verification: stacks-block-height 
    }))
    
    (print {action: "consumer-status-updated", consumer: consumer, eligible: eligible, updated-by: tx-sender})
    (ok true)
  )
)

;; Read-only Functions

;; Get distribution program info
(define-read-only (get-distribution-program (program-id uint))
  (map-get? distribution-programs program-id)
)

;; Get consumer eligibility info
(define-read-only (get-consumer-eligibility (consumer principal))
  (map-get? consumer-eligibility consumer)
)

;; Get distribution history
(define-read-only (get-distribution-history (program-id uint) (consumer principal) (distribution-id uint))
  (map-get? distribution-history { program-id: program-id, consumer: consumer, distribution-id: distribution-id })
)

;; Get monthly distributions
(define-read-only (get-monthly-distributions (consumer principal) (month uint) (year uint))
  (map-get? monthly-distributions { consumer: consumer, month: month, year: year })
)

;; Get agency permissions
(define-read-only (get-agency-permissions (agency principal))
  (map-get? agency-permissions agency)
)

;; Get distribution statistics
(define-read-only (get-distribution-stats)
  {
    total-programs: (var-get program-counter),
    active-programs: (var-get active-programs),
    total-distributed: (var-get total-distributed),
    total-distributions: (var-get distribution-counter),
    verification-active: (var-get verification-active)
  }
)

;; Check if consumer is eligible for program
(define-read-only (is-eligible-for-program (consumer principal) (program-id uint))
  (match (map-get? consumer-eligibility consumer)
    consumer-info 
      (and 
        (get is-eligible consumer-info)
        (>= stacks-block-height (get verification-expiry consumer-info))
        (match (map-get? distribution-programs program-id)
          program-info (get is-active program-info)
          false
        )
      )
    false
  )
)

;; Get remaining monthly limit for consumer
(define-read-only (get-remaining-monthly-limit (consumer principal))
  (let
    (
      (current-month (mod stacks-block-height u4320))
      (current-year (/ stacks-block-height u52560))
      (monthly-data (map-get? monthly-distributions { consumer: consumer, month: current-month, year: current-year }))
      (consumer-info (map-get? consumer-eligibility consumer))
    )
    (match monthly-data
      data (get remaining-monthly-limit data)
      (match consumer-info
        info (get monthly-limit info)
        u0
      )
    )
  )
)
