;; Apprentice Milestone Vault
;; A smart contract system for releasing apprenticeship payments upon verified skill milestone completion

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-already-claimed (err u106))
(define-constant err-not-enrolled (err u107))
(define-constant err-invalid-milestone (err u108))
(define-constant err-program-inactive (err u109))
(define-constant err-invalid-parameters (err u110))
(define-constant err-transfer-failed (err u111))
(define-constant err-not-verifier (err u112))

;; Data Variables
(define-data-var program-id-nonce uint u0)

;; Data Maps

;; Apprenticeship programs with funding and configuration
(define-map programs
  { program-id: uint }
  {
    coordinator: principal,
    total-funding: uint,
    remaining-funds: uint,
    milestone-count: uint,
    payment-per-milestone: uint,
    active: bool,
    created-at: uint
  }
)

;; Verifiers authorized to confirm milestone completions
(define-map program-verifiers
  { program-id: uint, verifier: principal }
  { authorized: bool }
)

;; Apprentice enrollment in programs
(define-map program-enrollments
  { program-id: uint, apprentice: principal }
  { 
    enrolled: bool,
    enrollment-date: uint,
    total-earned: uint
  }
)

;; Track milestone completions to prevent double payments
(define-map milestone-completions
  { program-id: uint, apprentice: principal, milestone-number: uint }
  {
    completed: bool,
    verified-by: principal,
    completion-date: uint,
    payment-amount: uint
  }
)

;; Payment history for transparency
(define-map payment-records
  { program-id: uint, apprentice: principal, payment-id: uint }
  {
    milestone-number: uint,
    amount: uint,
    paid-at: uint,
    verifier: principal
  }
)

;; Track payment count per apprentice per program
(define-map apprentice-payment-count
  { program-id: uint, apprentice: principal }
  { count: uint }
)

;; Read-Only Functions

;; Get program details
(define-read-only (get-program (program-id uint))
  (map-get? programs { program-id: program-id })
)

;; Check if address is authorized verifier
(define-read-only (is-verifier (program-id uint) (verifier principal))
  (default-to false
    (get authorized (map-get? program-verifiers { program-id: program-id, verifier: verifier }))
  )
)

;; Check apprentice enrollment status
(define-read-only (is-enrolled (program-id uint) (apprentice principal))
  (default-to false
    (get enrolled (map-get? program-enrollments { program-id: program-id, apprentice: apprentice }))
  )
)

;; Get apprentice enrollment details
(define-read-only (get-enrollment-info (program-id uint) (apprentice principal))
  (map-get? program-enrollments { program-id: program-id, apprentice: apprentice })
)

;; Check if milestone already completed
(define-read-only (is-milestone-completed (program-id uint) (apprentice principal) (milestone-number uint))
  (default-to false
    (get completed (map-get? milestone-completions 
      { program-id: program-id, apprentice: apprentice, milestone-number: milestone-number }))
  )
)

;; Get milestone completion details
(define-read-only (get-milestone-details (program-id uint) (apprentice principal) (milestone-number uint))
  (map-get? milestone-completions 
    { program-id: program-id, apprentice: apprentice, milestone-number: milestone-number })
)

;; Get payment record
(define-read-only (get-payment-record (program-id uint) (apprentice principal) (payment-id uint))
  (map-get? payment-records { program-id: program-id, apprentice: apprentice, payment-id: payment-id })
)

;; Get apprentice payment count
(define-read-only (get-payment-count (program-id uint) (apprentice principal))
  (default-to u0
    (get count (map-get? apprentice-payment-count { program-id: program-id, apprentice: apprentice }))
  )
)

;; Get current program ID nonce
(define-read-only (get-program-nonce)
  (var-get program-id-nonce)
)

;; Public Functions

;; Create new apprenticeship program
(define-public (create-program (milestone-count uint) (payment-per-milestone uint))
  (let
    (
      (new-program-id (+ (var-get program-id-nonce) u1))
      (total-funding (* milestone-count payment-per-milestone))
    )
    ;; Validate parameters
    (asserts! (> milestone-count u0) err-invalid-parameters)
    (asserts! (> payment-per-milestone u0) err-invalid-parameters)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? total-funding tx-sender (as-contract tx-sender)))
    
    ;; Create program record
    (map-set programs
      { program-id: new-program-id }
      {
        coordinator: tx-sender,
        total-funding: total-funding,
        remaining-funds: total-funding,
        milestone-count: milestone-count,
        payment-per-milestone: payment-per-milestone,
        active: true,
        created-at: burn-block-height
      }
    )
    
    ;; Increment nonce
    (var-set program-id-nonce new-program-id)
    
    (ok new-program-id)
  )
)

;; Add authorized verifier to program
(define-public (add-verifier (program-id uint) (verifier principal))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can add verifiers
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Add verifier
    (map-set program-verifiers
      { program-id: program-id, verifier: verifier }
      { authorized: true }
    )
    
    (ok true)
  )
)

;; Remove verifier authorization
(define-public (remove-verifier (program-id uint) (verifier principal))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can remove verifiers
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Remove verifier
    (map-set program-verifiers
      { program-id: program-id, verifier: verifier }
      { authorized: false }
    )
    
    (ok true)
  )
)

;; Enroll apprentice in program
(define-public (enroll-apprentice (program-id uint) (apprentice principal))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can enroll apprentices
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Program must be active
    (asserts! (get active program) err-program-inactive)
    
    ;; Enroll apprentice
    (map-set program-enrollments
      { program-id: program-id, apprentice: apprentice }
      {
        enrolled: true,
        enrollment-date: burn-block-height,
        total-earned: u0
      }
    )
    
    (ok true)
  )
)

;; Remove apprentice from program
(define-public (unenroll-apprentice (program-id uint) (apprentice principal))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can unenroll apprentices
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Update enrollment status
    (match (get-enrollment-info program-id apprentice)
      enrollment-info
        (begin
          (map-set program-enrollments
            { program-id: program-id, apprentice: apprentice }
            (merge enrollment-info { enrolled: false })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

;; Verify milestone completion and release payment
(define-public (verify-milestone (program-id uint) (apprentice principal) (milestone-number uint))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
      (payment-amount (get payment-per-milestone program))
      (current-payment-count (get-payment-count program-id apprentice))
    )
    ;; Verify caller is authorized verifier
    (asserts! (is-verifier program-id tx-sender) err-not-verifier)
    
    ;; Program must be active
    (asserts! (get active program) err-program-inactive)
    
    ;; Apprentice must be enrolled
    (asserts! (is-enrolled program-id apprentice) err-not-enrolled)
    
    ;; Validate milestone number
    (asserts! (> milestone-number u0) err-invalid-milestone)
    (asserts! (<= milestone-number (get milestone-count program)) err-invalid-milestone)
    
    ;; Check milestone not already completed
    (asserts! (not (is-milestone-completed program-id apprentice milestone-number)) err-already-claimed)
    
    ;; Check sufficient funds
    (asserts! (>= (get remaining-funds program) payment-amount) err-insufficient-funds)
    
    ;; Record milestone completion
    (map-set milestone-completions
      { program-id: program-id, apprentice: apprentice, milestone-number: milestone-number }
      {
        completed: true,
        verified-by: tx-sender,
        completion-date: burn-block-height,
        payment-amount: payment-amount
      }
    )
    
    ;; Record payment
    (map-set payment-records
      { program-id: program-id, apprentice: apprentice, payment-id: (+ current-payment-count u1) }
      {
        milestone-number: milestone-number,
        amount: payment-amount,
        paid-at: burn-block-height,
        verifier: tx-sender
      }
    )
    
    ;; Update payment count
    (map-set apprentice-payment-count
      { program-id: program-id, apprentice: apprentice }
      { count: (+ current-payment-count u1) }
    )
    
    ;; Update enrollment total earned
    (match (get-enrollment-info program-id apprentice)
      enrollment-info
        (map-set program-enrollments
          { program-id: program-id, apprentice: apprentice }
          (merge enrollment-info { total-earned: (+ (get total-earned enrollment-info) payment-amount) })
        )
      false
    )
    
    ;; Update program remaining funds
    (map-set programs
      { program-id: program-id }
      (merge program { remaining-funds: (- (get remaining-funds program) payment-amount) })
    )
    
    ;; Transfer payment to apprentice
    (try! (as-contract (stx-transfer? payment-amount tx-sender apprentice)))
    
    (ok payment-amount)
  )
)

;; Deactivate program
(define-public (deactivate-program (program-id uint))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can deactivate
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Update program status
    (map-set programs
      { program-id: program-id }
      (merge program { active: false })
    )
    
    (ok true)
  )
)

;; Reactivate program
(define-public (reactivate-program (program-id uint))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can reactivate
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Update program status
    (map-set programs
      { program-id: program-id }
      (merge program { active: true })
    )
    
    (ok true)
  )
)

;; Withdraw remaining funds (only for inactive programs)
(define-public (withdraw-remaining-funds (program-id uint))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
      (remaining (get remaining-funds program))
    )
    ;; Only coordinator can withdraw
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Program must be inactive
    (asserts! (not (get active program)) err-program-inactive)
    
    ;; Must have remaining funds
    (asserts! (> remaining u0) err-insufficient-funds)
    
    ;; Update program
    (map-set programs
      { program-id: program-id }
      (merge program { remaining-funds: u0 })
    )
    
    ;; Transfer funds back to coordinator
    (try! (as-contract (stx-transfer? remaining tx-sender (get coordinator program))))
    
    (ok remaining)
  )
)

;; Add additional funding to active program
(define-public (add-program-funding (program-id uint) (additional-amount uint))
  (let
    (
      (program (unwrap! (get-program program-id) err-not-found))
    )
    ;; Only coordinator can add funding
    (asserts! (is-eq tx-sender (get coordinator program)) err-unauthorized)
    
    ;; Validate amount
    (asserts! (> additional-amount u0) err-invalid-amount)
    
    ;; Transfer additional funds to contract
    (try! (stx-transfer? additional-amount tx-sender (as-contract tx-sender)))
    
    ;; Update program funding
    (map-set programs
      { program-id: program-id }
      (merge program 
        { 
          total-funding: (+ (get total-funding program) additional-amount),
          remaining-funds: (+ (get remaining-funds program) additional-amount)
        }
      )
    )
    
    (ok true)
  )
)

;; title: apprentice-vault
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

