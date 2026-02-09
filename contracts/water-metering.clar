;; Rural Water Metering Network Smart Contract
;; Tracks borehole usage and maintenance through IoT-linked blockchain records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-params (err u104))
(define-constant err-borehole-inactive (err u105))
(define-constant err-maintenance-required (err u106))
(define-constant err-capacity-exceeded (err u107))

;; Data Variables
(define-data-var borehole-nonce uint u0)
(define-data-var usage-record-nonce uint u0)
(define-data-var maintenance-nonce uint u0)
(define-data-var total-water-extracted uint u0)

;; Data Maps

;; Borehole Registry
(define-map boreholes
  { borehole-id: uint }
  {
    location-lat: int,
    location-long: int,
    capacity-liters-per-day: uint,
    installation-date: uint,
    status: (string-ascii 20),
    operator: principal,
    total-extracted: uint,
    last-maintenance: uint,
    maintenance-threshold: uint,
    equipment-type: (string-ascii 50),
    depth-meters: uint,
    active: bool
  }
)

;; Usage Records
(define-map usage-records
  { record-id: uint }
  {
    borehole-id: uint,
    volume-liters: uint,
    timestamp: uint,
    operator: principal,
    meter-reading: uint,
    iot-device-id: (string-ascii 50),
    purpose: (string-ascii 30)
  }
)

;; Maintenance Records
(define-map maintenance-records
  { maintenance-id: uint }
  {
    borehole-id: uint,
    scheduled-date: uint,
    completed-date: uint,
    technician: principal,
    maintenance-type: (string-ascii 40),
    cost-ustx: uint,
    parts-replaced: (string-ascii 100),
    status: (string-ascii 20),
    notes: (string-ascii 200)
  }
)

;; Authorized Operators
(define-map authorized-operators
  { operator: principal }
  {
    authorized: bool,
    registration-date: uint,
    boreholes-assigned: (list 20 uint),
    total-operations: uint
  }
)

;; Daily Usage Tracking
(define-map daily-usage
  { borehole-id: uint, day: uint }
  { volume-liters: uint, extraction-count: uint }
)

;; Monthly Usage Tracking
(define-map monthly-usage
  { borehole-id: uint, month: uint }
  { volume-liters: uint, extraction-count: uint }
)

;; Read-only functions

(define-read-only (get-borehole (borehole-id uint))
  (map-get? boreholes { borehole-id: borehole-id })
)

(define-read-only (get-usage-record (record-id uint))
  (map-get? usage-records { record-id: record-id })
)

(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records { maintenance-id: maintenance-id })
)

(define-read-only (get-operator-info (operator principal))
  (map-get? authorized-operators { operator: operator })
)

(define-read-only (is-operator-authorized (operator principal))
  (match (map-get? authorized-operators { operator: operator })
    operator-info (get authorized operator-info)
    false
  )
)

(define-read-only (get-daily-usage (borehole-id uint) (day uint))
  (default-to 
    { volume-liters: u0, extraction-count: u0 }
    (map-get? daily-usage { borehole-id: borehole-id, day: day })
  )
)

(define-read-only (get-monthly-usage (borehole-id uint) (month uint))
  (default-to 
    { volume-liters: u0, extraction-count: u0 }
    (map-get? monthly-usage { borehole-id: borehole-id, month: month })
  )
)

(define-read-only (get-borehole-nonce)
  (var-get borehole-nonce)
)

(define-read-only (get-usage-nonce)
  (var-get usage-record-nonce)
)

(define-read-only (get-total-water-extracted)
  (var-get total-water-extracted)
)

(define-read-only (calculate-daily-average (borehole-id uint) (days uint))
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) (err u0)))
      (total (get total-extracted borehole))
    )
    (if (> days u0)
      (ok (/ total days))
      (ok u0)
    )
  )
)

(define-read-only (check-capacity-status (borehole-id uint) (proposed-volume uint) (day-key uint))
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) (err u0)))
      (daily-data (get-daily-usage borehole-id day-key))
      (current-daily (get volume-liters daily-data))
      (capacity (get capacity-liters-per-day borehole))
    )
    (ok (< (+ current-daily proposed-volume) capacity))
  )
)

;; Public functions

(define-public (register-borehole 
    (location-lat int)
    (location-long int)
    (capacity-liters-per-day uint)
    (equipment-type (string-ascii 50))
    (depth-meters uint)
    (operator principal)
  )
  (let
    (
      (new-id (+ (var-get borehole-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> capacity-liters-per-day u0) err-invalid-params)
    (asserts! (> depth-meters u0) err-invalid-params)
    
    (map-set boreholes
      { borehole-id: new-id }
      {
        location-lat: location-lat,
        location-long: location-long,
        capacity-liters-per-day: capacity-liters-per-day,
        installation-date: burn-block-height,
        status: "operational",
        operator: operator,
        total-extracted: u0,
        last-maintenance: burn-block-height,
        maintenance-threshold: u50000000,
        equipment-type: equipment-type,
        depth-meters: depth-meters,
        active: true
      }
    )
    
    (var-set borehole-nonce new-id)
    (ok new-id)
  )
)

(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-eq operator contract-owner)) err-invalid-params)
    
    (map-set authorized-operators
      { operator: operator }
      {
        authorized: true,
        registration-date: burn-block-height,
        boreholes-assigned: (list),
        total-operations: u0
      }
    )
    (ok true)
  )
)

(define-public (revoke-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (match (map-get? authorized-operators { operator: operator })
      operator-info
        (begin
          (map-set authorized-operators
            { operator: operator }
            (merge operator-info { authorized: false })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

(define-public (record-usage
    (borehole-id uint)
    (volume-liters uint)
    (meter-reading uint)
    (iot-device-id (string-ascii 50))
    (purpose (string-ascii 30))
  )
  (let
    (
      (new-record-id (+ (var-get usage-record-nonce) u1))
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
      (day-key (/ burn-block-height u144))
      (month-key (/ burn-block-height u4320))
      (current-daily (get-daily-usage borehole-id day-key))
      (current-monthly (get-monthly-usage borehole-id month-key))
    )
    (asserts! (get active borehole) err-borehole-inactive)
    (asserts! (is-operator-authorized tx-sender) err-unauthorized)
    (asserts! (> volume-liters u0) err-invalid-params)
    
    ;; Check capacity
    (asserts! 
      (< (+ (get volume-liters current-daily) volume-liters) 
         (get capacity-liters-per-day borehole))
      err-capacity-exceeded
    )
    
    ;; Record usage
    (map-set usage-records
      { record-id: new-record-id }
      {
        borehole-id: borehole-id,
        volume-liters: volume-liters,
        timestamp: burn-block-height,
        operator: tx-sender,
        meter-reading: meter-reading,
        iot-device-id: iot-device-id,
        purpose: purpose
      }
    )
    
    ;; Update borehole totals
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { 
        total-extracted: (+ (get total-extracted borehole) volume-liters)
      })
    )
    
    ;; Update daily usage
    (map-set daily-usage
      { borehole-id: borehole-id, day: day-key }
      {
        volume-liters: (+ (get volume-liters current-daily) volume-liters),
        extraction-count: (+ (get extraction-count current-daily) u1)
      }
    )
    
    ;; Update monthly usage
    (map-set monthly-usage
      { borehole-id: borehole-id, month: month-key }
      {
        volume-liters: (+ (get volume-liters current-monthly) volume-liters),
        extraction-count: (+ (get extraction-count current-monthly) u1)
      }
    )
    
    ;; Update global total
    (var-set total-water-extracted 
      (+ (var-get total-water-extracted) volume-liters)
    )
    
    ;; Update operator stats
    (match (map-get? authorized-operators { operator: tx-sender })
      operator-info
        (map-set authorized-operators
          { operator: tx-sender }
          (merge operator-info { 
            total-operations: (+ (get total-operations operator-info) u1)
          })
        )
      true
    )
    
    (var-set usage-record-nonce new-record-id)
    (ok new-record-id)
  )
)

(define-public (schedule-maintenance
    (borehole-id uint)
    (scheduled-date uint)
    (maintenance-type (string-ascii 40))
    (estimated-cost uint)
  )
  (let
    (
      (new-maintenance-id (+ (var-get maintenance-nonce) u1))
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> scheduled-date burn-block-height) err-invalid-params)
    
    (map-set maintenance-records
      { maintenance-id: new-maintenance-id }
      {
        borehole-id: borehole-id,
        scheduled-date: scheduled-date,
        completed-date: u0,
        technician: contract-owner,
        maintenance-type: maintenance-type,
        cost-ustx: estimated-cost,
        parts-replaced: "",
        status: "scheduled",
        notes: ""
      }
    )
    
    (var-set maintenance-nonce new-maintenance-id)
    (ok new-maintenance-id)
  )
)

(define-public (complete-maintenance
    (maintenance-id uint)
    (parts-replaced (string-ascii 100))
    (actual-cost uint)
    (notes (string-ascii 200))
  )
  (let
    (
      (maintenance (unwrap! (get-maintenance-record maintenance-id) err-not-found))
      (borehole-id (get borehole-id maintenance))
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status maintenance) "scheduled") err-invalid-params)
    
    ;; Update maintenance record
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge maintenance {
        completed-date: burn-block-height,
        technician: tx-sender,
        cost-ustx: actual-cost,
        parts-replaced: parts-replaced,
        status: "completed",
        notes: notes
      })
    )
    
    ;; Update borehole last maintenance
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { last-maintenance: burn-block-height })
    )
    
    (ok true)
  )
)

(define-public (update-borehole-status
    (borehole-id uint)
    (new-status (string-ascii 20))
  )
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { status: new-status })
    )
    (ok true)
  )
)

(define-public (deactivate-borehole (borehole-id uint))
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { active: false, status: "deactivated" })
    )
    (ok true)
  )
)

(define-public (reactivate-borehole (borehole-id uint))
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { active: true, status: "operational" })
    )
    (ok true)
  )
)

(define-public (update-maintenance-threshold
    (borehole-id uint)
    (new-threshold uint)
  )
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-threshold u0) err-invalid-params)
    
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { maintenance-threshold: new-threshold })
    )
    (ok true)
  )
)

(define-public (assign-operator-to-borehole
    (borehole-id uint)
    (operator principal)
  )
  (let
    (
      (borehole (unwrap! (get-borehole borehole-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-operator-authorized operator) err-unauthorized)
    
    (map-set boreholes
      { borehole-id: borehole-id }
      (merge borehole { operator: operator })
    )
    (ok true)
  )
)

;; title: water-metering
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

