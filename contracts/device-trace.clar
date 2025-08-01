;; Medical Device Traceability Contract
;; Tracks surgical instruments and equipment from manufacturer to patient use

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-DEVICE-NOT-FOUND (err u201))
(define-constant ERR-INVALID-STATUS (err u202))
(define-constant ERR-DEVICE-EXISTS (err u203))
(define-constant ERR-INVALID-INPUT (err u204))

;; Device Status Constants
(define-constant STATUS-MANUFACTURED u1)
(define-constant STATUS-STERILIZED u2)
(define-constant STATUS-DISTRIBUTED u3)
(define-constant STATUS-IN-USE u4)
(define-constant STATUS-MAINTENANCE u5)
(define-constant STATUS-RETIRED u6)

;; Data Variables
(define-data-var next-device-id uint u1)

;; Data Maps
(define-map authorized-handlers principal bool)
(define-map medical-devices
  uint
  {
    manufacturer: principal,
    device-name: (string-ascii 100),
    serial-number: (string-ascii 50),
    device-type: (string-ascii 50),
    manufacturing-date: uint,
    sterilization-date: uint,
    current-status: uint,
    current-location: (string-ascii 100),
    patient-uses: uint,
    maintenance-count: uint,
    created-at: uint
  }
)

(define-map device-usage-history
  {device-id: uint, usage-id: uint}
  {
    patient-id: (string-ascii 50),
    procedure-type: (string-ascii 100),
    healthcare-provider: principal,
    usage-date: uint,
    duration-minutes: uint,
    outcome: (string-ascii 50)
  }
)

(define-map device-maintenance-records
  {device-id: uint, maintenance-id: uint}
  {
    technician: principal,
    maintenance-type: (string-ascii 50),
    maintenance-date: uint,
    issues-found: (string-ascii 200),
    resolution: (string-ascii 200),
    next-maintenance-due: uint
  }
)

(define-map device-usage-count uint uint)
(define-map device-maintenance-count uint uint)

;; Authorization Functions
(define-public (authorize-handler (handler principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-handlers handler true))
  )
)

(define-public (revoke-handler (handler principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-handlers handler false))
  )
)

;; Device Registration
(define-public (register-device
  (device-name (string-ascii 100))
  (serial-number (string-ascii 50))
  (device-type (string-ascii 50))
  (manufacturing-date uint)
)
  (let
    (
      (device-id (var-get next-device-id))
      (is-authorized (default-to false (map-get? authorized-handlers tx-sender)))
    )
    (asserts! is-authorized ERR-NOT-AUTHORIZED)
    (asserts! (> (len device-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len serial-number) u0) ERR-INVALID-INPUT)

    (map-set medical-devices device-id {
      manufacturer: tx-sender,
      device-name: device-name,
      serial-number: serial-number,
      device-type: device-type,
      manufacturing-date: manufacturing-date,
      sterilization-date: u0,
      current-status: STATUS-MANUFACTURED,
      current-location: "Manufacturing Facility",
      patient-uses: u0,
      maintenance-count: u0,
      created-at: block-height
    })

    (map-set device-usage-count device-id u0)
    (map-set device-maintenance-count device-id u0)
    (var-set next-device-id (+ device-id u1))
    (ok device-id)
  )
)

;; Status Update Functions
(define-public (update-device-status
  (device-id uint)
  (new-status uint)
  (location (string-ascii 100))
)
  (let
    (
      (device (unwrap! (map-get? medical-devices device-id) ERR-DEVICE-NOT-FOUND))
      (is-authorized (default-to false (map-get? authorized-handlers tx-sender)))
    )
    (asserts! is-authorized ERR-NOT-AUTHORIZED)
    (asserts! (and (>= new-status u1) (<= new-status u6)) ERR-INVALID-STATUS)

    (map-set medical-devices device-id
      (merge device {
        current-status: new-status,
        current-location: location
      })
    )
    (ok true)
  )
)

(define-public (record-sterilization
  (device-id uint)
  (sterilization-date uint)
)
  (let
    (
      (device (unwrap! (map-get? medical-devices device-id) ERR-DEVICE-NOT-FOUND))
      (is-authorized (default-to false (map-get? authorized-handlers tx-sender)))
    )
    (asserts! is-authorized ERR-NOT-AUTHORIZED)

    (map-set medical-devices device-id
      (merge device {
        sterilization-date: sterilization-date,
        current-status: STATUS-STERILIZED
      })
    )
    (ok true)
  )
)

;; Usage Tracking
(define-public (record-device-usage
  (device-id uint)
  (patient-id (string-ascii 50))
  (procedure-type (string-ascii 100))
  (duration-minutes uint)
  (outcome (string-ascii 50))
)
  (let
    (
      (device (unwrap! (map-get? medical-devices device-id) ERR-DEVICE-NOT-FOUND))
      (is-authorized (default-to false (map-get? authorized-handlers tx-sender)))
      (usage-count (default-to u0 (map-get? device-usage-count device-id)))
      (new-usage-count (+ usage-count u1))
    )
    (asserts! is-authorized ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get current-status device) STATUS-IN-USE) ERR-INVALID-STATUS)

    (map-set device-usage-history
      {device-id: device-id, usage-id: new-usage-count}
      {
        patient-id: patient-id,
        procedure-type: procedure-type,
        healthcare-provider: tx-sender,
        usage-date: block-height,
        duration-minutes: duration-minutes,
        outcome: outcome
      }
    )

    (map-set device-usage-count device-id new-usage-count)

    (map-set medical-devices device-id
      (merge device {patient-uses: new-usage-count})
    )

    (ok new-usage-count)
  )
)

;; Maintenance Tracking
(define-public (record-maintenance
  (device-id uint)
  (maintenance-type (string-ascii 50))
  (issues-found (string-ascii 200))
  (resolution (string-ascii 200))
  (next-maintenance-due uint)
)
  (let
    (
      (device (unwrap! (map-get? medical-devices device-id) ERR-DEVICE-NOT-FOUND))
      (is-authorized (default-to false (map-get? authorized-handlers tx-sender)))
      (maintenance-count (default-to u0 (map-get? device-maintenance-count device-id)))
      (new-maintenance-count (+ maintenance-count u1))
    )
    (asserts! is-authorized ERR-NOT-AUTHORIZED)

    (map-set device-maintenance-records
      {device-id: device-id, maintenance-id: new-maintenance-count}
      {
        technician: tx-sender,
        maintenance-type: maintenance-type,
        maintenance-date: block-height,
        issues-found: issues-found,
        resolution: resolution,
        next-maintenance-due: next-maintenance-due
      }
    )

    (map-set device-maintenance-count device-id new-maintenance-count)

    (map-set medical-devices device-id
      (merge device {
        maintenance-count: new-maintenance-count,
        current-status: STATUS-MAINTENANCE
      })
    )

    (ok new-maintenance-count)
  )
)

;; Read-only Functions
(define-read-only (get-device (device-id uint))
  (map-get? medical-devices device-id)
)

(define-read-only (get-device-usage (device-id uint) (usage-id uint))
  (map-get? device-usage-history {device-id: device-id, usage-id: usage-id})
)

(define-read-only (get-maintenance-record (device-id uint) (maintenance-id uint))
  (map-get? device-maintenance-records {device-id: device-id, maintenance-id: maintenance-id})
)

(define-read-only (get-device-usage-count (device-id uint))
  (default-to u0 (map-get? device-usage-count device-id))
)

(define-read-only (get-device-maintenance-count (device-id uint))
  (default-to u0 (map-get? device-maintenance-count device-id))
)

(define-read-only (is-handler-authorized (handler principal))
  (default-to false (map-get? authorized-handlers handler))
)

(define-read-only (get-device-status (device-id uint))
  (match (map-get? medical-devices device-id)
    device (get current-status device)
    u0
  )
)
