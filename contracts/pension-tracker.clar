;; Pension Contribution Tracker Smart Contract
;; Maintains an immutable record of retirement contributions across multiple employers

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_ALREADY_REGISTERED (err u101))
(define-constant ERR_NOT_FOUND (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_INVALID_EMPLOYER (err u104))
(define-constant ERR_EMPLOYEE_NOT_REGISTERED (err u105))
(define-constant ERR_EMPLOYER_NOT_VERIFIED (err u106))
(define-constant ERR_INVALID_CONTRIBUTION_TYPE (err u107))
(define-constant ERR_INVALID_DATE (err u108))
(define-constant ERR_ALREADY_EXISTS (err u109))
(define-constant ERR_INVALID_PARAMETERS (err u110))

;; Data Variables
(define-data-var total-employees uint u0)
(define-data-var total-employers uint u0)
(define-data-var total-contributions uint u0)
(define-data-var global-contribution-sum uint u0)

;; Employee Profile Structure
(define-map employees
  principal
  {
    full-name: (string-ascii 100),
    registration-block: uint,
    lifetime-total: uint,
    contribution-count: uint,
    is-active: bool,
    last-contribution-block: uint,
    employee-id: uint
  }
)

;; Employer Registry
(define-map employers
  principal
  {
    company-name: (string-ascii 100),
    registration-block: uint,
    is-verified: bool,
    total-contributed: uint,
    employee-count: uint,
    employer-id: uint
  }
)

;; Individual Contribution Records
(define-map contribution-records
  { employee: principal, contribution-id: uint }
  {
    employer: principal,
    amount: uint,
    contribution-type: (string-ascii 20),
    block-height: uint,
    year: uint,
    month: uint,
    description: (string-ascii 200)
  }
)

;; Employee-Employer Relationship Tracking
(define-map employment-relationships
  { employee: principal, employer: principal }
  {
    start-block: uint,
    total-from-employer: uint,
    contribution-count: uint,
    is-current: bool,
    last-contribution-block: uint
  }
)

;; Monthly Aggregation for Quick Lookups
(define-map monthly-totals
  { employee: principal, year: uint, month: uint }
  {
    total-amount: uint,
    contribution-count: uint
  }
)

;; Yearly Aggregation
(define-map yearly-totals
  { employee: principal, year: uint }
  {
    total-amount: uint,
    contribution-count: uint,
    employer-count: uint
  }
)

;; Employer Verification Log
(define-map employer-verification-history
  { employer: principal, verification-id: uint }
  {
    verified-by: principal,
    verification-block: uint,
    status: bool
  }
)

;; Employee Contribution Counter
(define-map employee-contribution-counter
  principal
  uint
)

;; Employer Verification Counter
(define-map employer-verification-counter
  principal
  uint
)

;; Register Employee
(define-public (register-employee (full-name (string-ascii 100)))
  (let
    (
      (caller tx-sender)
      (current-block stacks-block-height)
      (new-employee-id (+ (var-get total-employees) u1))
    )
    (asserts! (is-none (map-get? employees caller)) ERR_ALREADY_REGISTERED)
    (asserts! (> (len full-name) u0) ERR_INVALID_PARAMETERS)
    
    (map-set employees caller {
      full-name: full-name,
      registration-block: current-block,
      lifetime-total: u0,
      contribution-count: u0,
      is-active: true,
      last-contribution-block: u0,
      employee-id: new-employee-id
    })
    
    (map-set employee-contribution-counter caller u0)
    (var-set total-employees new-employee-id)
    (ok new-employee-id)
  )
)

;; Register Employer (only contract owner)
(define-public (register-employer (employer principal) (company-name (string-ascii 100)))
  (let
    (
      (current-block stacks-block-height)
      (new-employer-id (+ (var-get total-employers) u1))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? employers employer)) ERR_ALREADY_REGISTERED)
    (asserts! (> (len company-name) u0) ERR_INVALID_PARAMETERS)
    
    (map-set employers employer {
      company-name: company-name,
      registration-block: current-block,
      is-verified: false,
      total-contributed: u0,
      employee-count: u0,
      employer-id: new-employer-id
    })
    
    (map-set employer-verification-counter employer u0)
    (var-set total-employers new-employer-id)
    (ok new-employer-id)
  )
)

;; Verify Employer (only contract owner)
(define-public (verify-employer (employer principal))
  (let
    (
      (employer-data (unwrap! (map-get? employers employer) ERR_NOT_FOUND))
      (verification-count (default-to u0 (map-get? employer-verification-counter employer)))
      (new-verification-id (+ verification-count u1))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set employers employer (merge employer-data { is-verified: true }))
    
    (map-set employer-verification-history 
      { employer: employer, verification-id: new-verification-id }
      {
        verified-by: tx-sender,
        verification-block: stacks-block-height,
        status: true
      }
    )
    
    (map-set employer-verification-counter employer new-verification-id)
    (ok true)
  )
)

;; Record Contribution
(define-public (record-contribution 
  (employee principal)
  (amount uint)
  (contribution-type (string-ascii 20))
  (year uint)
  (month uint)
  (description (string-ascii 200))
)
  (let
    (
      (employer tx-sender)
      (employer-data (unwrap! (map-get? employers employer) ERR_INVALID_EMPLOYER))
      (employee-data (unwrap! (map-get? employees employee) ERR_EMPLOYEE_NOT_REGISTERED))
      (contribution-count (default-to u0 (map-get? employee-contribution-counter employee)))
      (new-contribution-id (+ contribution-count u1))
      (current-block stacks-block-height)
      (relationship-key { employee: employee, employer: employer })
      (existing-relationship (map-get? employment-relationships relationship-key))
      (monthly-key { employee: employee, year: year, month: month })
      (existing-monthly (map-get? monthly-totals monthly-key))
      (yearly-key { employee: employee, year: year })
      (existing-yearly (map-get? yearly-totals yearly-key))
    )
    (asserts! (get is-verified employer-data) ERR_EMPLOYER_NOT_VERIFIED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (and (>= month u1) (<= month u12)) ERR_INVALID_DATE)
    (asserts! (>= year u2020) ERR_INVALID_DATE)
    (asserts! (> (len contribution-type) u0) ERR_INVALID_CONTRIBUTION_TYPE)
    
    ;; Record individual contribution
    (map-set contribution-records
      { employee: employee, contribution-id: new-contribution-id }
      {
        employer: employer,
        amount: amount,
        contribution-type: contribution-type,
        block-height: current-block,
        year: year,
        month: month,
        description: description
      }
    )
    
    ;; Update employee totals
    (map-set employees employee (merge employee-data {
      lifetime-total: (+ (get lifetime-total employee-data) amount),
      contribution-count: (+ (get contribution-count employee-data) u1),
      last-contribution-block: current-block
    }))
    
    ;; Update employer totals
    (map-set employers employer (merge employer-data {
      total-contributed: (+ (get total-contributed employer-data) amount)
    }))
    
    ;; Update or create employment relationship
    (match existing-relationship
      relationship
        (map-set employment-relationships relationship-key (merge relationship {
          total-from-employer: (+ (get total-from-employer relationship) amount),
          contribution-count: (+ (get contribution-count relationship) u1),
          last-contribution-block: current-block
        }))
      (map-set employment-relationships relationship-key {
        start-block: current-block,
        total-from-employer: amount,
        contribution-count: u1,
        is-current: true,
        last-contribution-block: current-block
      })
    )
    
    ;; Update monthly totals
    (match existing-monthly
      monthly
        (map-set monthly-totals monthly-key (merge monthly {
          total-amount: (+ (get total-amount monthly) amount),
          contribution-count: (+ (get contribution-count monthly) u1)
        }))
      (map-set monthly-totals monthly-key {
        total-amount: amount,
        contribution-count: u1
      })
    )
    
    ;; Update yearly totals
    (match existing-yearly
      yearly
        (map-set yearly-totals yearly-key (merge yearly {
          total-amount: (+ (get total-amount yearly) amount),
          contribution-count: (+ (get contribution-count yearly) u1)
        }))
      (map-set yearly-totals yearly-key {
        total-amount: amount,
        contribution-count: u1,
        employer-count: u1
      })
    )
    
    ;; Update counters
    (map-set employee-contribution-counter employee new-contribution-id)
    (var-set total-contributions (+ (var-get total-contributions) u1))
    (var-set global-contribution-sum (+ (var-get global-contribution-sum) amount))
    
    (ok new-contribution-id)
  )
)

;; Update Employee Status
(define-public (update-employee-status (is-active bool))
  (let
    (
      (employee tx-sender)
      (employee-data (unwrap! (map-get? employees employee) ERR_NOT_FOUND))
    )
    (map-set employees employee (merge employee-data { is-active: is-active }))
    (ok true)
  )
)

;; Update Employment Relationship Status
(define-public (end-employment (employer principal))
  (let
    (
      (employee tx-sender)
      (relationship-key { employee: employee, employer: employer })
      (relationship (unwrap! (map-get? employment-relationships relationship-key) ERR_NOT_FOUND))
    )
    (map-set employment-relationships relationship-key (merge relationship { is-current: false }))
    (ok true)
  )
)

;; Read-only functions

;; Get Employee Profile
(define-read-only (get-employee-profile (employee principal))
  (ok (map-get? employees employee))
)

;; Get Employer Profile
(define-read-only (get-employer-profile (employer principal))
  (ok (map-get? employers employer))
)

;; Get Specific Contribution
(define-read-only (get-contribution-record (employee principal) (contribution-id uint))
  (ok (map-get? contribution-records { employee: employee, contribution-id: contribution-id }))
)

;; Get Employment Relationship
(define-read-only (get-employment-relationship (employee principal) (employer principal))
  (ok (map-get? employment-relationships { employee: employee, employer: employer }))
)

;; Get Monthly Total
(define-read-only (get-monthly-total (employee principal) (year uint) (month uint))
  (ok (map-get? monthly-totals { employee: employee, year: year, month: month }))
)

;; Get Yearly Total
(define-read-only (get-yearly-total (employee principal) (year uint))
  (ok (map-get? yearly-totals { employee: employee, year: year }))
)

;; Get Employee Lifetime Total
(define-read-only (get-employee-lifetime-total (employee principal))
  (match (map-get? employees employee)
    employee-data (ok (get lifetime-total employee-data))
    ERR_NOT_FOUND
  )
)

;; Get Employee Contribution Count
(define-read-only (get-employee-contribution-count (employee principal))
  (ok (default-to u0 (map-get? employee-contribution-counter employee)))
)

;; Get Employer Total Contributed
(define-read-only (get-employer-total-contributed (employer principal))
  (match (map-get? employers employer)
    employer-data (ok (get total-contributed employer-data))
    ERR_NOT_FOUND
  )
)

;; Check if Employee is Registered
(define-read-only (is-employee-registered (employee principal))
  (ok (is-some (map-get? employees employee)))
)

;; Check if Employer is Verified
(define-read-only (is-employer-verified (employer principal))
  (match (map-get? employers employer)
    employer-data (ok (get is-verified employer-data))
    (ok false)
  )
)

;; Get Global Statistics
(define-read-only (get-global-stats)
  (ok {
    total-employees: (var-get total-employees),
    total-employers: (var-get total-employers),
    total-contributions: (var-get total-contributions),
    global-contribution-sum: (var-get global-contribution-sum)
  })
)

;; Get Contract Owner
(define-read-only (get-contract-owner)
  (ok CONTRACT_OWNER)
)

;; Check if Address is Contract Owner
(define-read-only (is-contract-owner (address principal))
  (ok (is-eq address CONTRACT_OWNER))
)

;; Get Employer Verification Status
(define-read-only (get-verification-record (employer principal) (verification-id uint))
  (ok (map-get? employer-verification-history { employer: employer, verification-id: verification-id }))
)

;; Calculate contribution percentage for specific employer
(define-read-only (get-employer-contribution-percentage (employee principal) (employer principal))
  (let
    (
      (employee-data (unwrap! (map-get? employees employee) ERR_NOT_FOUND))
      (relationship (unwrap! (map-get? employment-relationships { employee: employee, employer: employer }) ERR_NOT_FOUND))
      (lifetime-total (get lifetime-total employee-data))
      (employer-total (get total-from-employer relationship))
    )
    (if (is-eq lifetime-total u0)
      (ok u0)
      (ok (/ (* employer-total u10000) lifetime-total))
    )
  )
)

;; Validate contribution data before recording
(define-read-only (validate-contribution-data 
  (employee principal)
  (employer principal)
  (amount uint)
  (year uint)
  (month uint)
)
  (let
    (
      (employer-data (map-get? employers employer))
      (employee-data (map-get? employees employee))
    )
    (ok {
      employer-exists: (is-some employer-data),
      employee-exists: (is-some employee-data),
      employer-verified: (match employer-data
        data (get is-verified data)
        false
      ),
      amount-valid: (> amount u0),
      date-valid: (and (and (>= month u1) (<= month u12)) (>= year u2020))
    })
  )
)

;; title: pension-tracker
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

