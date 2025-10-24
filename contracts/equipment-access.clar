;; Equipment Access Management Contract
;; Manages access to makerspace equipment including registration, bookings, training verification, and maintenance tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-equipment-unavailable (err u104))
(define-constant err-training-required (err u105))
(define-constant err-invalid-booking (err u106))
(define-constant err-maintenance-mode (err u107))

;; Data Variables
(define-data-var equipment-counter uint u0)
(define-data-var booking-counter uint u0)
(define-data-var maintenance-counter uint u0)

;; Equipment registration map
(define-map equipment
  { equipment-id: uint }
  {
    name: (string-ascii 100),
    category: (string-ascii 50),
    description: (string-ascii 500),
    requires-training: bool,
    available: bool,
    in-maintenance: bool,
    registered-at: uint,
    total-usage-hours: uint
  }
)

;; Member training certifications
(define-map training-certifications
  { member: principal, equipment-id: uint }
  {
    certified: bool,
    certified-at: uint,
    certified-by: principal
  }
)

;; Equipment bookings
(define-map bookings
  { booking-id: uint }
  {
    equipment-id: uint,
    member: principal,
    start-time: uint,
    duration: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Active usage tracking
(define-map active-usage
  { equipment-id: uint }
  {
    user: principal,
    started-at: uint,
    booking-id: uint
  }
)

;; Maintenance records
(define-map maintenance-records
  { maintenance-id: uint }
  {
    equipment-id: uint,
    reported-by: principal,
    issue-description: (string-ascii 500),
    status: (string-ascii 20),
    reported-at: uint,
    resolved-at: (optional uint)
  }
)

;; Member access permissions
(define-map member-permissions
  { member: principal }
  {
    active: bool,
    joined-at: uint,
    total-bookings: uint,
    completed-hours: uint
  }
)

;; Equipment administrators
(define-map equipment-admins
  { admin: principal }
  { authorized: bool }
)

;; Public Functions

;; Register new equipment
(define-public (register-equipment (name (string-ascii 100)) (category (string-ascii 50)) (description (string-ascii 500)) (requires-training bool))
  (let
    (
      (equipment-id (+ (var-get equipment-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? equipment { equipment-id: equipment-id })) err-already-exists)
    
    (map-set equipment
      { equipment-id: equipment-id }
      {
        name: name,
        category: category,
        description: description,
        requires-training: requires-training,
        available: true,
        in-maintenance: false,
        registered-at: stacks-block-height,
        total-usage-hours: u0
      }
    )
    (var-set equipment-counter equipment-id)
    (ok equipment-id)
  )
)

;; Register member
(define-public (register-member (member principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? member-permissions { member: member })) err-already-exists)
    
    (map-set member-permissions
      { member: member }
      {
        active: true,
        joined-at: stacks-block-height,
        total-bookings: u0,
        completed-hours: u0
      }
    )
    (ok true)
  )
)

;; Certify member training
(define-public (certify-training (member principal) (equipment-id uint))
  (let
    (
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-some (map-get? equipment-admins { admin: tx-sender }))) err-unauthorized)
    
    (map-set training-certifications
      { member: member, equipment-id: equipment-id }
      {
        certified: true,
        certified-at: stacks-block-height,
        certified-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Create equipment booking
(define-public (create-booking (equipment-id uint) (start-time uint) (duration uint))
  (let
    (
      (booking-id (+ (var-get booking-counter) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (member-data (unwrap! (map-get? member-permissions { member: tx-sender }) err-unauthorized))
    )
    (asserts! (get available equipment-data) err-equipment-unavailable)
    (asserts! (not (get in-maintenance equipment-data)) err-maintenance-mode)
    (asserts! (get active member-data) err-unauthorized)
    
    ;; Check training requirement
    (if (get requires-training equipment-data)
      (let
        (
          (cert (map-get? training-certifications { member: tx-sender, equipment-id: equipment-id }))
        )
        (asserts! (and (is-some cert) (get certified (unwrap-panic cert))) err-training-required)
      )
      true
    )
    
    (map-set bookings
      { booking-id: booking-id }
      {
        equipment-id: equipment-id,
        member: tx-sender,
        start-time: start-time,
        duration: duration,
        status: "confirmed",
        created-at: stacks-block-height
      }
    )
    
    ;; Update member stats
    (map-set member-permissions
      { member: tx-sender }
      (merge member-data { total-bookings: (+ (get total-bookings member-data) u1) })
    )
    
    (var-set booking-counter booking-id)
    (ok booking-id)
  )
)

;; Start equipment usage
(define-public (start-usage (booking-id uint))
  (let
    (
      (booking-data (unwrap! (map-get? bookings { booking-id: booking-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id booking-data) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get member booking-data)) err-unauthorized)
    (asserts! (is-eq (get status booking-data) "confirmed") err-invalid-booking)
    (asserts! (is-none (map-get? active-usage { equipment-id: (get equipment-id booking-data) })) err-equipment-unavailable)
    
    (map-set active-usage
      { equipment-id: (get equipment-id booking-data) }
      {
        user: tx-sender,
        started-at: stacks-block-height,
        booking-id: booking-id
      }
    )
    
    (map-set bookings
      { booking-id: booking-id }
      (merge booking-data { status: "in-use" })
    )
    
    (ok true)
  )
)

;; End equipment usage
(define-public (end-usage (equipment-id uint))
  (let
    (
      (usage-data (unwrap! (map-get? active-usage { equipment-id: equipment-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (booking-data (unwrap! (map-get? bookings { booking-id: (get booking-id usage-data) }) err-not-found))
      (member-data (unwrap! (map-get? member-permissions { member: tx-sender }) err-unauthorized))
      (usage-duration (- stacks-block-height (get started-at usage-data)))
    )
    (asserts! (is-eq tx-sender (get user usage-data)) err-unauthorized)
    
    ;; Update equipment usage hours
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { total-usage-hours: (+ (get total-usage-hours equipment-data) usage-duration) })
    )
    
    ;; Update member completed hours
    (map-set member-permissions
      { member: tx-sender }
      (merge member-data { completed-hours: (+ (get completed-hours member-data) usage-duration) })
    )
    
    ;; Update booking status
    (map-set bookings
      { booking-id: (get booking-id usage-data) }
      (merge booking-data { status: "completed" })
    )
    
    ;; Remove active usage
    (map-delete active-usage { equipment-id: equipment-id })
    
    (ok usage-duration)
  )
)

;; Report maintenance issue
(define-public (report-maintenance (equipment-id uint) (issue-description (string-ascii 500)))
  (let
    (
      (maintenance-id (+ (var-get maintenance-counter) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      {
        equipment-id: equipment-id,
        reported-by: tx-sender,
        issue-description: issue-description,
        status: "pending",
        reported-at: stacks-block-height,
        resolved-at: none
      }
    )
    
    ;; Mark equipment as in maintenance
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { in-maintenance: true, available: false })
    )
    
    (var-set maintenance-counter maintenance-id)
    (ok maintenance-id)
  )
)

;; Resolve maintenance issue
(define-public (resolve-maintenance (maintenance-id uint))
  (let
    (
      (maintenance-data (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id maintenance-data) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-some (map-get? equipment-admins { admin: tx-sender }))) err-unauthorized)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge maintenance-data { status: "resolved", resolved-at: (some stacks-block-height) })
    )
    
    ;; Mark equipment as available again
    (map-set equipment
      { equipment-id: (get equipment-id maintenance-data) }
      (merge equipment-data { in-maintenance: false, available: true })
    )
    
    (ok true)
  )
)

;; Cancel booking
(define-public (cancel-booking (booking-id uint))
  (let
    (
      (booking-data (unwrap! (map-get? bookings { booking-id: booking-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get member booking-data)) err-unauthorized)
    (asserts! (is-eq (get status booking-data) "confirmed") err-invalid-booking)
    
    (map-set bookings
      { booking-id: booking-id }
      (merge booking-data { status: "cancelled" })
    )
    
    (ok true)
  )
)

;; Add equipment administrator
(define-public (add-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set equipment-admins { admin: admin } { authorized: true })
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-booking (booking-id uint))
  (map-get? bookings { booking-id: booking-id })
)

(define-read-only (get-member-permissions (member principal))
  (map-get? member-permissions { member: member })
)

(define-read-only (get-training-certification (member principal) (equipment-id uint))
  (map-get? training-certifications { member: member, equipment-id: equipment-id })
)

(define-read-only (get-active-usage (equipment-id uint))
  (map-get? active-usage { equipment-id: equipment-id })
)

(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records { maintenance-id: maintenance-id })
)

(define-read-only (get-equipment-counter)
  (ok (var-get equipment-counter))
)

(define-read-only (get-booking-counter)
  (ok (var-get booking-counter))
)

;; title: equipment-access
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

