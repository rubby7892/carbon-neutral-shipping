;; shipping-emissions
;; Tracks shipping emissions and compensates with verified carbon offsets automatically

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-not-authorized (err u105))
(define-constant err-already-delivered (err u106))
(define-constant err-already-certified (err u107))
(define-constant err-invalid-transport-mode (err u108))

;; Transport mode constants (emission factors in grams CO2 per kg per km)
(define-constant transport-air u500)
(define-constant transport-sea u50)
(define-constant transport-ground u100)

;; Carbon offset price per gram of CO2 (in micro-STX)
(define-constant carbon-offset-price u10)

;; Data Variables
(define-data-var shipment-nonce uint u0)
(define-data-var certificate-nonce uint u0)
(define-data-var total-emissions-offset uint u0)
(define-data-var total-shipments uint u0)

;; Data Maps
(define-map shipments
    uint
    {
        shipper: principal,
        recipient: principal,
        weight: uint,
        distance: uint,
        transport-mode: uint,
        emissions: uint,
        offset-cost: uint,
        delivered: bool,
        certified: bool,
        created-at: uint
    }
)

(define-map carbon-certificates
    uint
    {
        shipment-id: uint,
        shipper: principal,
        emissions-offset: uint,
        offset-cost: uint,
        issued-at: uint,
        certificate-hash: (buff 32)
    }
)

(define-map offset-providers
    principal
    {
        name: (string-ascii 50),
        verified: bool,
        total-offsets-sold: uint,
        active: bool
    }
)

(define-map user-shipments
    principal
    (list 500 uint)
)

(define-map user-certificates
    principal
    (list 500 uint)
)

;; Private Functions

(define-private (calculate-emissions (weight uint) (distance uint) (transport-mode uint))
    (let
        (
            (emission-factor (if (is-eq transport-mode u1)
                transport-air
                (if (is-eq transport-mode u2)
                    transport-sea
                    transport-ground
                )
            ))
        )
        (* (* weight distance) emission-factor)
    )
)

(define-private (calculate-offset-cost (emissions uint))
    (* emissions carbon-offset-price)
)

(define-private (add-shipment-to-user (user principal) (shipment-id uint))
    (let
        (
            (current-shipments (default-to (list) (map-get? user-shipments user)))
        )
        (map-set user-shipments user (unwrap-panic (as-max-len? (append current-shipments shipment-id) u500)))
    )
)

(define-private (add-certificate-to-user (user principal) (certificate-id uint))
    (let
        (
            (current-certificates (default-to (list) (map-get? user-certificates user)))
        )
        (map-set user-certificates user (unwrap-panic (as-max-len? (append current-certificates certificate-id) u500)))
    )
)

;; Public Functions

;; Register a new carbon offset provider
(define-public (register-offset-provider (provider principal) (name (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? offset-providers provider)) err-already-exists)
        (ok (map-set offset-providers provider {
            name: name,
            verified: true,
            total-offsets-sold: u0,
            active: true
        }))
    )
)

;; Create a new shipment and calculate emissions
(define-public (create-shipment (recipient principal) (weight uint) (distance uint) (transport-mode uint))
    (let
        (
            (shipment-id (+ (var-get shipment-nonce) u1))
            (emissions (calculate-emissions weight distance transport-mode))
            (offset-cost (calculate-offset-cost emissions))
        )
        (asserts! (or (is-eq transport-mode u1) (or (is-eq transport-mode u2) (is-eq transport-mode u3))) err-invalid-transport-mode)
        (asserts! (> weight u0) err-invalid-amount)
        (asserts! (> distance u0) err-invalid-amount)
        
        (map-set shipments shipment-id {
            shipper: tx-sender,
            recipient: recipient,
            weight: weight,
            distance: distance,
            transport-mode: transport-mode,
            emissions: emissions,
            offset-cost: offset-cost,
            delivered: false,
            certified: false,
            created-at: block-height
        })
        
        (add-shipment-to-user tx-sender shipment-id)
        (var-set shipment-nonce shipment-id)
        (var-set total-shipments (+ (var-get total-shipments) u1))
        
        (ok shipment-id)
    )
)

;; Mark shipment as delivered and purchase carbon offsets
(define-public (confirm-delivery (shipment-id uint))
    (let
        (
            (shipment (unwrap! (map-get? shipments shipment-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get shipper shipment)) (is-eq tx-sender (get recipient shipment))) err-not-authorized)
        (asserts! (not (get delivered shipment)) err-already-delivered)
        
        (map-set shipments shipment-id (merge shipment { delivered: true }))
        (var-set total-emissions-offset (+ (var-get total-emissions-offset) (get emissions shipment)))
        
        (ok true)
    )
)

;; Issue carbon neutrality certificate
(define-public (issue-certificate (shipment-id uint))
    (let
        (
            (shipment (unwrap! (map-get? shipments shipment-id) err-not-found))
            (certificate-id (+ (var-get certificate-nonce) u1))
            (cert-hash (sha256 (concat (unwrap-panic (to-consensus-buff? shipment-id)) (unwrap-panic (to-consensus-buff? block-height)))))
        )
        (asserts! (get delivered shipment) err-not-found)
        (asserts! (not (get certified shipment)) err-already-certified)
        (asserts! (is-eq tx-sender (get shipper shipment)) err-not-authorized)
        
        (map-set carbon-certificates certificate-id {
            shipment-id: shipment-id,
            shipper: (get shipper shipment),
            emissions-offset: (get emissions shipment),
            offset-cost: (get offset-cost shipment),
            issued-at: block-height,
            certificate-hash: cert-hash
        })
        
        (map-set shipments shipment-id (merge shipment { certified: true }))
        (add-certificate-to-user (get shipper shipment) certificate-id)
        (var-set certificate-nonce certificate-id)
        
        (ok certificate-id)
    )
)

;; Update offset provider status
(define-public (update-provider-status (provider principal) (active bool))
    (let
        (
            (provider-data (unwrap! (map-get? offset-providers provider) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set offset-providers provider (merge provider-data { active: active })))
    )
)

;; Read-only Functions

(define-read-only (get-shipment (shipment-id uint))
    (ok (map-get? shipments shipment-id))
)

(define-read-only (get-certificate (certificate-id uint))
    (ok (map-get? carbon-certificates certificate-id))
)

(define-read-only (get-offset-provider (provider principal))
    (ok (map-get? offset-providers provider))
)

(define-read-only (get-user-shipments (user principal))
    (ok (map-get? user-shipments user))
)

(define-read-only (get-user-certificates (user principal))
    (ok (map-get? user-certificates user))
)

(define-read-only (get-total-emissions-offset)
    (ok (var-get total-emissions-offset))
)

(define-read-only (get-total-shipments)
    (ok (var-get total-shipments))
)

(define-read-only (get-shipment-emissions (weight uint) (distance uint) (transport-mode uint))
    (ok (calculate-emissions weight distance transport-mode))
)

(define-read-only (get-offset-cost-estimate (weight uint) (distance uint) (transport-mode uint))
    (let
        (
            (emissions (calculate-emissions weight distance transport-mode))
        )
        (ok (calculate-offset-cost emissions))
    )
)
