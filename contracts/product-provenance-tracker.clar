;; Product Provenance Tracker Smart Contract
;; Track product origin, verify authenticity, monitor custody transfers, ensure compliance standards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-transfer (err u104))
(define-constant err-not-compliant (err u105))
(define-constant err-invalid-status (err u106))

;; Data Variables
(define-data-var product-counter uint u0)
(define-data-var transfer-counter uint u0)

;; Product status types
(define-constant STATUS-REGISTERED u1)
(define-constant STATUS-IN-TRANSIT u2)
(define-constant STATUS-DELIVERED u3)
(define-constant STATUS-VERIFIED u4)
(define-constant STATUS-FLAGGED u5)

;; Data Maps

;; Product registry
(define-map products
  { product-id: uint }
  {
    manufacturer: principal,
    name: (string-ascii 100),
    origin: (string-ascii 100),
    production-date: uint,
    current-holder: principal,
    status: uint,
    is-compliant: bool,
    certification-hash: (string-ascii 64),
    created-at: uint
  }
)

;; Transfer history
(define-map transfers
  { transfer-id: uint }
  {
    product-id: uint,
    from: principal,
    to: principal,
    location: (string-ascii 100),
    timestamp: uint,
    notes: (string-ascii 200)
  }
)

;; Product transfer history tracking
(define-map product-transfers
  { product-id: uint, transfer-index: uint }
  { transfer-id: uint }
)

(define-map product-transfer-count
  { product-id: uint }
  { count: uint }
)

;; Compliance records
(define-map compliance-records
  { product-id: uint, record-index: uint }
  {
    inspector: principal,
    is-compliant: bool,
    inspection-date: uint,
    notes: (string-ascii 200)
  }
)

(define-map compliance-record-count
  { product-id: uint }
  { count: uint }
)

;; Authorized participants
(define-map authorized-participants
  { participant: principal }
  { authorized: bool, role: (string-ascii 50) }
)

;; Read-only functions

;; Get product information
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Get transfer information
(define-read-only (get-transfer (transfer-id uint))
  (map-get? transfers { transfer-id: transfer-id })
)

;; Get product transfer count
(define-read-only (get-product-transfer-count (product-id uint))
  (default-to { count: u0 }
    (map-get? product-transfer-count { product-id: product-id }))
)

;; Get specific product transfer
(define-read-only (get-product-transfer (product-id uint) (transfer-index uint))
  (match (map-get? product-transfers { product-id: product-id, transfer-index: transfer-index })
    transfer-ref (map-get? transfers { transfer-id: (get transfer-id transfer-ref) })
    none
  )
)

;; Get compliance record count
(define-read-only (get-compliance-record-count (product-id uint))
  (default-to { count: u0 }
    (map-get? compliance-record-count { product-id: product-id }))
)

;; Get compliance record
(define-read-only (get-compliance-record (product-id uint) (record-index uint))
  (map-get? compliance-records { product-id: product-id, record-index: record-index })
)

;; Check if participant is authorized
(define-read-only (is-authorized (participant principal))
  (match (map-get? authorized-participants { participant: participant })
    auth-record (get authorized auth-record)
    false
  )
)

;; Get participant authorization info
(define-read-only (get-authorization (participant principal))
  (map-get? authorized-participants { participant: participant })
)

;; Verify product authenticity
(define-read-only (verify-product (product-id uint))
  (match (map-get? products { product-id: product-id })
    product (ok {
      exists: true,
      manufacturer: (get manufacturer product),
      is-compliant: (get is-compliant product),
      status: (get status product),
      current-holder: (get current-holder product)
    })
    (err err-not-found)
  )
)

;; Get current product holder
(define-read-only (get-current-holder (product-id uint))
  (match (map-get? products { product-id: product-id })
    product (ok (get current-holder product))
    (err err-not-found)
  )
)

;; Public functions

;; Register new product
(define-public (register-product
  (name (string-ascii 100))
  (origin (string-ascii 100))
  (production-date uint)
  (certification-hash (string-ascii 64)))
  (let
    (
      (new-product-id (+ (var-get product-counter) u1))
    )
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? products { product-id: new-product-id })) err-already-exists)
    
    (map-set products
      { product-id: new-product-id }
      {
        manufacturer: tx-sender,
        name: name,
        origin: origin,
        production-date: production-date,
        current-holder: tx-sender,
        status: STATUS-REGISTERED,
        is-compliant: true,
        certification-hash: certification-hash,
        created-at: block-height
      }
    )
    
    (var-set product-counter new-product-id)
    (ok new-product-id)
  )
)

;; Transfer product custody
(define-public (transfer-product
  (product-id uint)
  (to principal)
  (location (string-ascii 100))
  (notes (string-ascii 200)))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
      (new-transfer-id (+ (var-get transfer-counter) u1))
      (transfer-count (get count (get-product-transfer-count product-id)))
    )
    (asserts! (is-eq (get current-holder product) tx-sender) err-unauthorized)
    (asserts! (is-authorized to) err-unauthorized)
    (asserts! (not (is-eq tx-sender to)) err-invalid-transfer)
    
    ;; Create transfer record
    (map-set transfers
      { transfer-id: new-transfer-id }
      {
        product-id: product-id,
        from: tx-sender,
        to: to,
        location: location,
        timestamp: block-height,
        notes: notes
      }
    )
    
    ;; Link transfer to product
    (map-set product-transfers
      { product-id: product-id, transfer-index: transfer-count }
      { transfer-id: new-transfer-id }
    )
    
    ;; Update transfer count
    (map-set product-transfer-count
      { product-id: product-id }
      { count: (+ transfer-count u1) }
    )
    
    ;; Update product holder and status
    (map-set products
      { product-id: product-id }
      (merge product {
        current-holder: to,
        status: STATUS-IN-TRANSIT
      })
    )
    
    (var-set transfer-counter new-transfer-id)
    (ok new-transfer-id)
  )
)

;; Update product status
(define-public (update-product-status (product-id uint) (new-status uint))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
    )
    (asserts! (is-eq (get current-holder product) tx-sender) err-unauthorized)
    (asserts! (or (is-eq new-status STATUS-REGISTERED)
                  (is-eq new-status STATUS-IN-TRANSIT)
                  (is-eq new-status STATUS-DELIVERED)
                  (is-eq new-status STATUS-VERIFIED)
                  (is-eq new-status STATUS-FLAGGED)) err-invalid-status)
    
    (map-set products
      { product-id: product-id }
      (merge product { status: new-status })
    )
    (ok true)
  )
)

;; Record compliance inspection
(define-public (record-compliance
  (product-id uint)
  (is-compliant bool)
  (notes (string-ascii 200)))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
      (record-count (get count (get-compliance-record-count product-id)))
    )
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    ;; Add compliance record
    (map-set compliance-records
      { product-id: product-id, record-index: record-count }
      {
        inspector: tx-sender,
        is-compliant: is-compliant,
        inspection-date: block-height,
        notes: notes
      }
    )
    
    ;; Update record count
    (map-set compliance-record-count
      { product-id: product-id }
      { count: (+ record-count u1) }
    )
    
    ;; Update product compliance status
    (map-set products
      { product-id: product-id }
      (merge product { is-compliant: is-compliant })
    )
    
    (ok record-count)
  )
)

;; Authorize participant
(define-public (authorize-participant (participant principal) (role (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-participants
      { participant: participant }
      { authorized: true, role: role }
    )
    (ok true)
  )
)

;; Revoke participant authorization
(define-public (revoke-authorization (participant principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-participants
      { participant: participant }
      { authorized: false, role: "" }
    )
    (ok true)
  )
)

;; Update certification hash
(define-public (update-certification (product-id uint) (new-hash (string-ascii 64)))
  (let
    (
      (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
    )
    (asserts! (is-eq (get manufacturer product) tx-sender) err-unauthorized)
    
    (map-set products
      { product-id: product-id }
      (merge product { certification-hash: new-hash })
    )
    (ok true)
  )
)

;; Initialize contract owner as authorized
(map-set authorized-participants
  { participant: contract-owner }
  { authorized: true, role: "owner" }
)


;; title: product-provenance-tracker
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

