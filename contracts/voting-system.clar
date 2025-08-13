;; Digital Voting System Contract
;; Manages secure online voting and election processes

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-INPUT (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-NOT-FOUND (err u103))
(define-constant ERR-VOTING-CLOSED (err u107))
(define-constant ERR-ALREADY-VOTED (err u108))
(define-constant ERR-INSUFFICIENT-VERIFICATION (err u109))

;; Data Variables
(define-data-var next-election-id uint u1)
(define-data-var system-active bool true)

;; Data Maps
(define-map elections
  { election-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 500),
    created-by: principal,
    start-block: uint,
    end-block: uint,
    min-verification-level: uint,
    status: (string-ascii 20),
    total-votes: uint,
    created-at: uint
  }
)

(define-map candidates
  { election-id: uint, candidate-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 300),
    vote-count: uint,
    active: bool
  }
)

(define-map votes
  { election-id: uint, voter: principal }
  {
    candidate-id: uint,
    vote-hash: (buff 32),
    timestamp: uint,
    verified: bool
  }
)

(define-map election-officials
  { official: principal }
  {
    name: (string-ascii 100),
    authorization-level: uint,
    active: bool
  }
)

(define-map voter-eligibility
  { election-id: uint, voter: principal }
  {
    eligible: bool,
    verification-level: uint,
    registered-at: uint
  }
)

;; Private Functions
(define-private (is-election-official (user principal))
  (match (map-get? election-officials { official: user })
    official-data (get active official-data)
    false
  )
)

(define-private (get-official-level (user principal))
  (match (map-get? election-officials { official: user })
    official-data (get authorization-level official-data)
    u0
  )
)

(define-private (is-voting-period-active (election-id uint))
  (match (map-get? elections { election-id: election-id })
    election-data (and
      (>= block-height (get start-block election-data))
      (<= block-height (get end-block election-data))
      (is-eq (get status election-data) "active")
    )
    false
  )
)

(define-private (has-voted (election-id uint) (voter principal))
  (is-some (map-get? votes { election-id: election-id, voter: voter }))
)

;; Public Functions

;; Add Election Official
(define-public (add-election-official (official principal) (name (string-ascii 100)) (auth-level uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (and (> auth-level u0) (<= auth-level u3)) ERR-INVALID-INPUT)
    (ok (map-set election-officials
      { official: official }
      {
        name: name,
        authorization-level: auth-level,
        active: true
      }
    ))
  )
)

;; Create Election
(define-public (create-election
  (title (string-ascii 200))
  (description (string-ascii 500))
  (start-block uint)
  (end-block uint)
  (min-verification-level uint))
  (let ((election-id (var-get next-election-id)))
    (begin
      (asserts! (is-election-official tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (>= (get-official-level tx-sender) u2) ERR-NOT-AUTHORIZED)
      (asserts! (> end-block start-block) ERR-INVALID-INPUT)
      (asserts! (> start-block block-height) ERR-INVALID-INPUT)
      (asserts! (and (> min-verification-level u0) (<= min-verification-level u5)) ERR-INVALID-INPUT)

      (map-set elections
        { election-id: election-id }
        {
          title: title,
          description: description,
          created-by: tx-sender,
          start-block: start-block,
          end-block: end-block,
          min-verification-level: min-verification-level,
          status: "created",
          total-votes: u0,
          created-at: block-height
        }
      )

      (var-set next-election-id (+ election-id u1))
      (ok election-id)
    )
  )
)

;; Add Candidate
(define-public (add-candidate (election-id uint) (candidate-id uint) (name (string-ascii 100)) (description (string-ascii 300)))
  (let ((election-data (unwrap! (map-get? elections { election-id: election-id }) ERR-NOT-FOUND)))
    (begin
      (asserts! (is-election-official tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status election-data) "created") ERR-VOTING-CLOSED)
      (asserts! (is-none (map-get? candidates { election-id: election-id, candidate-id: candidate-id })) ERR-ALREADY-EXISTS)

      (ok (map-set candidates
        { election-id: election-id, candidate-id: candidate-id }
        {
          name: name,
          description: description,
          vote-count: u0,
          active: true
        }
      ))
    )
  )
)

;; Register Voter
(define-public (register-voter (election-id uint) (voter principal) (verification-level uint))
  (let ((election-data (unwrap! (map-get? elections { election-id: election-id }) ERR-NOT-FOUND)))
    (begin
      (asserts! (is-election-official tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (>= verification-level (get min-verification-level election-data)) ERR-INSUFFICIENT-VERIFICATION)

      (ok (map-set voter-eligibility
        { election-id: election-id, voter: voter }
        {
          eligible: true,
          verification-level: verification-level,
          registered-at: block-height
        }
      ))
    )
  )
)

;; Activate Election
(define-public (activate-election (election-id uint))
  (let ((election-data (unwrap! (map-get? elections { election-id: election-id }) ERR-NOT-FOUND)))
    (begin
      (asserts! (is-election-official tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get created-by election-data) tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status election-data) "created") ERR-INVALID-INPUT)

      (map-set elections
        { election-id: election-id }
        (merge election-data { status: "active" })
      )
      (ok true)
    )
  )
)

;; Cast Vote
(define-public (cast-vote (election-id uint) (candidate-id uint) (vote-hash (buff 32)))
  (let (
    (election-data (unwrap! (map-get? elections { election-id: election-id }) ERR-NOT-FOUND))
    (candidate-data (unwrap! (map-get? candidates { election-id: election-id, candidate-id: candidate-id }) ERR-NOT-FOUND))
    (eligibility (unwrap! (map-get? voter-eligibility { election-id: election-id, voter: tx-sender }) ERR-NOT-AUTHORIZED))
  )
    (begin
      (asserts! (get eligible eligibility) ERR-NOT-AUTHORIZED)
      (asserts! (is-voting-period-active election-id) ERR-VOTING-CLOSED)
      (asserts! (not (has-voted election-id tx-sender)) ERR-ALREADY-VOTED)
      (asserts! (get active candidate-data) ERR-INVALID-INPUT)

      ;; Record vote
      (map-set votes
        { election-id: election-id, voter: tx-sender }
        {
          candidate-id: candidate-id,
          vote-hash: vote-hash,
          timestamp: block-height,
          verified: true
        }
      )

      ;; Update candidate vote count
      (map-set candidates
        { election-id: election-id, candidate-id: candidate-id }
        (merge candidate-data { vote-count: (+ (get vote-count candidate-data) u1) })
      )

      ;; Update total votes
      (map-set elections
        { election-id: election-id }
        (merge election-data { total-votes: (+ (get total-votes election-data) u1) })
      )

      (ok true)
    )
  )
)

;; Close Election
(define-public (close-election (election-id uint))
  (let ((election-data (unwrap! (map-get? elections { election-id: election-id }) ERR-NOT-FOUND)))
    (begin
      (asserts! (is-election-official tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get created-by election-data) tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (>= block-height (get end-block election-data)) ERR-VOTING-CLOSED)

      (map-set elections
        { election-id: election-id }
        (merge election-data { status: "closed" })
      )
      (ok true)
    )
  )
)

;; Read-only Functions

;; Get Election
(define-read-only (get-election (election-id uint))
  (map-get? elections { election-id: election-id })
)

;; Get Candidate
(define-read-only (get-candidate (election-id uint) (candidate-id uint))
  (map-get? candidates { election-id: election-id, candidate-id: candidate-id })
)

;; Get Vote
(define-read-only (get-vote (election-id uint) (voter principal))
  (map-get? votes { election-id: election-id, voter: voter })
)

;; Check Voter Eligibility
(define-read-only (is-voter-eligible (election-id uint) (voter principal))
  (match (map-get? voter-eligibility { election-id: election-id, voter: voter })
    eligibility-data (get eligible eligibility-data)
    false
  )
)

;; Get Election Results
(define-read-only (get-election-results (election-id uint))
  (map-get? elections { election-id: election-id })
)

;; Check if Voting is Active
(define-read-only (is-voting-active (election-id uint))
  (is-voting-period-active election-id)
)

;; Get System Status
(define-read-only (get-system-status)
  {
    active: (var-get system-active),
    next-election-id: (var-get next-election-id),
    contract-owner: CONTRACT-OWNER
  }
)
