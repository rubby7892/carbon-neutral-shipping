;; Smart Contract
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID (err u102))

(define-data-var nonce uint u0)

(define-map entities
  { id: uint }
  {
    owner: principal,
    data: (string-ascii 100),
    created: uint,
    is-active: bool
  }
)

(define-read-only (get-entity (id uint))
  (map-get? entities { id: id })
)

(define-read-only (get-nonce)
  (ok (var-get nonce))
)

(define-public (create-entity (data (string-ascii 100)))
  (let
    ((new-id (+ (var-get nonce) u1)))
    (map-set entities
      { id: new-id }
      {
        owner: tx-sender,
        data: data,
        created: block-height,
        is-active: true
      }
    )
    (var-set nonce new-id)
    (ok new-id)
  )
)

(define-public (update-entity (id uint) (data (string-ascii 100)))
  (let
    ((entity (unwrap! (get-entity id) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner entity)) ERR-NOT-AUTHORIZED)
    (map-set entities
      { id: id }
      (merge entity { data: data })
    )
    (ok true)
  )
)

(define-public (deactivate-entity (id uint))
  (let
    ((entity (unwrap! (get-entity id) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner entity)) ERR-NOT-AUTHORIZED)
    (map-set entities
      { id: id }
      (merge entity { is-active: false })
    )
    (ok true)
  )
)

(define-public (admin-update (id uint) (data (string-ascii 100)))
  (let
    ((entity (unwrap! (get-entity id) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set entities
      { id: id }
      (merge entity { data: data })
    )
    (ok true)
  )
)

(define-map registry
  { key: (string-ascii 50) }
  { value: (string-ascii 200), updated: uint }
)

(define-public (set-registry (key (string-ascii 50)) (value (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set registry
      { key: key }
      { value: value, updated: block-height }
    )
    (ok true)
  )
)

(define-read-only (get-registry (key (string-ascii 50)))
  (map-get? registry { key: key })
)

(define-map participants
  { participant: principal }
  {
    joined: uint,
    score: uint,
    is-verified: bool
  }
)

(define-public (register-participant)
  (begin
    (map-set participants
      { participant: tx-sender }
      {
        joined: block-height,
        score: u100,
        is-verified: false
      }
    )
    (ok true)
  )
)

(define-public (verify-participant (participant principal))
  (let
    ((p (unwrap! (map-get? participants { participant: participant }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set participants
      { participant: participant }
      (merge p { is-verified: true })
    )
    (ok true)
  )
)

(define-read-only (get-participant (participant principal))
  (map-get? participants { participant: participant })
)

(define-map transactions
  { tx-id: uint }
  {
    from: principal,
    to: principal,
    amount: uint,
    executed: uint
  }
)

(define-public (record-transaction (to principal) (amount uint))
  (let
    ((tx-id (+ (var-get nonce) u1)))
    (map-set transactions
      { tx-id: tx-id }
      {
        from: tx-sender,
        to: to,
        amount: amount,
        executed: block-height
      }
    )
    (var-set nonce tx-id)
    (ok tx-id)
  )
)

(define-read-only (get-transaction (tx-id uint))
  (map-get? transactions { tx-id: tx-id })
)
