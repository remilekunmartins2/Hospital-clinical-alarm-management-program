;; title: alarm-management-coordinator
;; version: 1.0.0
;; summary: Hospital clinical alarm management and fatigue reduction
;; description: Customize alarm settings, reduce false alarms, train staff, monitor response,
;;              and prevent alarm fatigue for patient safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-priority (err u104))
(define-constant err-invalid-alarm-type (err u105))

;; Priority levels
(define-constant priority-critical u4)
(define-constant priority-high u3)
(define-constant priority-medium u2)
(define-constant priority-low u1)

;; Alarm types
(define-constant type-physiologic u1)
(define-constant type-technical u2)
(define-constant type-advisory u3)

;; Data Variables
(define-data-var configuration-counter uint u0)
(define-data-var alarm-event-counter uint u0)
(define-data-var training-counter uint u0)

;; Data Maps

;; Device alarm configurations
(define-map alarm-configurations
    { config-id: uint }
    {
        device-type: (string-ascii 64),
        unit-id: (string-ascii 64),
        parameter-name: (string-ascii 128),
        default-threshold: uint,
        custom-threshold: (optional uint),
        lower-limit: uint,
        upper-limit: uint,
        enabled: bool,
        configured-by: principal,
        configuration-date: uint,
        rationale: (string-utf8 500)
    }
)

;; Alarm event log
(define-map alarm-events
    { event-id: uint }
    {
        device-id: (string-ascii 128),
        unit-id: (string-ascii 64),
        alarm-type: uint,
        priority: uint,
        parameter-name: (string-ascii 128),
        alarm-value: uint,
        activation-time: uint,
        acknowledgment-time: (optional uint),
        response-time: (optional uint),
        responder: (optional principal),
        actionable: bool,
        false-alarm: bool,
        patient-harm: bool,
        notes: (string-utf8 500)
    }
)

;; Staff training records
(define-map staff-training
    { training-id: uint }
    {
        staff-member: principal,
        role: (string-ascii 64),
        training-type: (string-ascii 128),
        completion-date: uint,
        expiration-date: uint,
        competency-score: uint,
        trainer: principal,
        certification: bool
    }
)

;; Authorized clinical staff
(define-map clinical-staff
    { staff: principal }
    {
        authorized: bool,
        role: (string-ascii 64),
        unit-id: (string-ascii 64),
        added-at: uint
    }
)

;; Unit statistics
(define-map unit-stats
    { unit-id: (string-ascii 64) }
    {
        total-alarms: uint,
        actionable-alarms: uint,
        false-alarms: uint,
        average-response-time: uint,
        critical-missed: uint,
        staff-trained: uint
    }
)

;; Device registry
(define-map device-registry
    { device-id: (string-ascii 128) }
    {
        device-type: (string-ascii 64),
        unit-id: (string-ascii 64),
        manufacturer: (string-ascii 128),
        model: (string-ascii 128),
        install-date: uint,
        active: bool
    }
)

;; Public Functions

;; Add clinical staff
(define-public (add-staff (staff principal) (role (string-ascii 64)) (unit-id (string-ascii 64)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set clinical-staff
            { staff: staff }
            { authorized: true, role: role, unit-id: unit-id, added-at: block-height }
        ))
    )
)

;; Remove clinical staff
(define-public (remove-staff (staff principal))
    (let
        (
            (staff-record (unwrap! (map-get? clinical-staff { staff: staff }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set clinical-staff
            { staff: staff }
            (merge staff-record { authorized: false })
        ))
    )
)

;; Register device
(define-public (register-device
    (device-id (string-ascii 128))
    (device-type (string-ascii 64))
    (unit-id (string-ascii 64))
    (manufacturer (string-ascii 128))
    (model (string-ascii 128))
)
    (begin
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (ok (map-set device-registry
            { device-id: device-id }
            {
                device-type: device-type,
                unit-id: unit-id,
                manufacturer: manufacturer,
                model: model,
                install-date: block-height,
                active: true
            }
        ))
    )
)

;; Configure alarm parameters
(define-public (configure-alarm-parameters
    (device-type (string-ascii 64))
    (unit-id (string-ascii 64))
    (parameter-name (string-ascii 128))
    (default-threshold uint)
    (custom-threshold (optional uint))
    (lower-limit uint)
    (upper-limit uint)
    (rationale (string-utf8 500))
)
    (let
        (
            (config-id (+ (var-get configuration-counter) u1))
        )
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (map-set alarm-configurations
            { config-id: config-id }
            {
                device-type: device-type,
                unit-id: unit-id,
                parameter-name: parameter-name,
                default-threshold: default-threshold,
                custom-threshold: custom-threshold,
                lower-limit: lower-limit,
                upper-limit: upper-limit,
                enabled: true,
                configured-by: tx-sender,
                configuration-date: block-height,
                rationale: rationale
            }
        )
        (var-set configuration-counter config-id)
        (ok config-id)
    )
)

;; Log alarm event
(define-public (log-alarm-event
    (device-id (string-ascii 128))
    (unit-id (string-ascii 64))
    (alarm-type uint)
    (priority uint)
    (parameter-name (string-ascii 128))
    (alarm-value uint)
    (actionable bool)
    (false-alarm bool)
    (patient-harm bool)
    (notes (string-utf8 500))
)
    (let
        (
            (event-id (+ (var-get alarm-event-counter) u1))
            (unit-statistics (default-to
                { total-alarms: u0, actionable-alarms: u0, false-alarms: u0,
                  average-response-time: u0, critical-missed: u0, staff-trained: u0 }
                (map-get? unit-stats { unit-id: unit-id })
            ))
        )
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (asserts! (or (is-eq alarm-type type-physiologic)
                     (or (is-eq alarm-type type-technical)
                         (is-eq alarm-type type-advisory))) err-invalid-alarm-type)
        (asserts! (or (is-eq priority priority-critical)
                     (or (is-eq priority priority-high)
                         (or (is-eq priority priority-medium)
                             (is-eq priority priority-low)))) err-invalid-priority)
        (map-set alarm-events
            { event-id: event-id }
            {
                device-id: device-id,
                unit-id: unit-id,
                alarm-type: alarm-type,
                priority: priority,
                parameter-name: parameter-name,
                alarm-value: alarm-value,
                activation-time: block-height,
                acknowledgment-time: none,
                response-time: none,
                responder: none,
                actionable: actionable,
                false-alarm: false-alarm,
                patient-harm: patient-harm,
                notes: notes
            }
        )
        (var-set alarm-event-counter event-id)
        (map-set unit-stats
            { unit-id: unit-id }
            (merge unit-statistics {
                total-alarms: (+ (get total-alarms unit-statistics) u1),
                actionable-alarms: (if actionable (+ (get actionable-alarms unit-statistics) u1) (get actionable-alarms unit-statistics)),
                false-alarms: (if false-alarm (+ (get false-alarms unit-statistics) u1) (get false-alarms unit-statistics))
            })
        )
        (ok event-id)
    )
)

;; Update alarm response
(define-public (update-alarm-response
    (event-id uint)
    (acknowledgment-time uint)
    (response-time uint)
)
    (let
        (
            (event (unwrap! (map-get? alarm-events { event-id: event-id }) err-not-found))
        )
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (ok (map-set alarm-events
            { event-id: event-id }
            (merge event {
                acknowledgment-time: (some acknowledgment-time),
                response-time: (some response-time),
                responder: (some tx-sender)
            })
        ))
    )
)

;; Register staff training
(define-public (register-staff-training
    (staff-member principal)
    (role (string-ascii 64))
    (training-type (string-ascii 128))
    (expiration-date uint)
    (competency-score uint)
)
    (let
        (
            (training-id (+ (var-get training-counter) u1))
        )
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (map-set staff-training
            { training-id: training-id }
            {
                staff-member: staff-member,
                role: role,
                training-type: training-type,
                completion-date: block-height,
                expiration-date: expiration-date,
                competency-score: competency-score,
                trainer: tx-sender,
                certification: (>= competency-score u80)
            }
        )
        (var-set training-counter training-id)
        (ok training-id)
    )
)

;; Disable alarm configuration
(define-public (disable-alarm-config (config-id uint))
    (let
        (
            (config (unwrap! (map-get? alarm-configurations { config-id: config-id }) err-not-found))
        )
        (asserts! (is-authorized-staff tx-sender) err-unauthorized)
        (ok (map-set alarm-configurations
            { config-id: config-id }
            (merge config { enabled: false })
        ))
    )
)

;; Read-only Functions

;; Get alarm configuration
(define-read-only (get-alarm-configuration (config-id uint))
    (map-get? alarm-configurations { config-id: config-id })
)

;; Get alarm event
(define-read-only (get-alarm-event (event-id uint))
    (map-get? alarm-events { event-id: event-id })
)

;; Get staff training record
(define-read-only (get-training-record (training-id uint))
    (map-get? staff-training { training-id: training-id })
)

;; Get unit statistics
(define-read-only (get-unit-statistics (unit-id (string-ascii 64)))
    (map-get? unit-stats { unit-id: unit-id })
)

;; Get device info
(define-read-only (get-device-info (device-id (string-ascii 128)))
    (map-get? device-registry { device-id: device-id })
)

;; Check if staff is authorized
(define-read-only (is-staff-authorized (staff principal))
    (match (map-get? clinical-staff { staff: staff })
        staff-record (get authorized staff-record)
        false
    )
)

;; Get counters
(define-read-only (get-configuration-counter)
    (var-get configuration-counter)
)

(define-read-only (get-alarm-event-counter)
    (var-get alarm-event-counter)
)

(define-read-only (get-training-counter)
    (var-get training-counter)
)

;; Private Functions

;; Check if caller is authorized staff
(define-private (is-authorized-staff (caller principal))
    (or (is-eq caller contract-owner)
        (match (map-get? clinical-staff { staff: caller })
            staff-record (get authorized staff-record)
            false
        )
    )
)

