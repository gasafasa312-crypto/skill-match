;; title: SkillMatch - Blockchain Skills Matching DAO
;; version: 1.0.0
;; summary: A decentralized platform for matching blockchain skills with job opportunities
;; description: DAO-based hiring recommendations system built on Stacks blockchain

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-proposal-not-active (err u106))
(define-constant err-already-voted (err u107))

(define-constant min-skill-level u1)
(define-constant max-skill-level u10)
(define-constant min-experience-years u0)
(define-constant max-experience-years u50)
(define-constant proposal-duration u1440) ;; 24 hours in blocks (10 min blocks)
(define-constant min-vote-threshold u100) ;; minimum votes needed

;; data variables
(define-data-var next-user-id uint u1)
(define-data-var next-job-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var total-users uint u0)
(define-data-var total-jobs uint u0)
(define-data-var platform-fee uint u100) ;; 1% fee
(define-data-var dao-treasury uint u0)

;; data maps
(define-map users
  { user-id: uint }
  {
    address: principal,
    profile-type: (string-ascii 20), ;; "job-seeker" or "employer"
    reputation-score: uint,
    total-matches: uint,
    created-at: uint,
    is-active: bool
  }
)

(define-map user-skills
  { user-id: uint, skill-name: (string-ascii 50) }
  {
    proficiency-level: uint, ;; 1-10 scale
    experience-years: uint,
    is-verified: bool,
    last-updated: uint
  }
)

(define-map jobs
  { job-id: uint }
  {
    employer-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    required-experience: uint,
    salary-range-min: uint,
    salary-range-max: uint,
    is-active: bool,
    created-at: uint,
    filled-at: (optional uint)
  }
)

(define-map job-requirements
  { job-id: uint, skill-name: (string-ascii 50) }
  {
    min-level: uint,
    min-experience: uint,
    is-required: bool
  }
)

(define-map user-addresses
  { address: principal }
  { user-id: uint }
)

(define-map job-matches
  { job-id: uint, user-id: uint }
  {
    match-score: uint, ;; 0-100 compatibility score
    created-at: uint,
    status: (string-ascii 20) ;; "pending", "contacted", "hired", "rejected"
  }
)

(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: (string-ascii 30),
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    is-executed: bool,
    status: (string-ascii 20)
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, block-height: uint }
)

;; public functions

;; Register user profile (job seeker or employer)
(define-public (register-user-profile (profile-type (string-ascii 20)))
  (let
    (
      (user-id (var-get next-user-id))
      (caller tx-sender)
    )
    (asserts! (or (is-eq profile-type "job-seeker") (is-eq profile-type "employer")) err-invalid-params)
    (asserts! (is-none (map-get? user-addresses { address: caller })) err-already-exists)
    
    (map-set users
      { user-id: user-id }
      {
        address: caller,
        profile-type: profile-type,
        reputation-score: u0,
        total-matches: u0,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    
    (map-set user-addresses { address: caller } { user-id: user-id })
    (var-set next-user-id (+ user-id u1))
    (var-set total-users (+ (var-get total-users) u1))
    
    (ok user-id)
  )
)

;; Add skill to user profile
(define-public (add-user-skill (skill-name (string-ascii 50)) (proficiency-level uint) (experience-years uint))
  (let
    (
      (caller tx-sender)
      (user-data (unwrap! (map-get? user-addresses { address: caller }) err-not-found))
      (user-id (get user-id user-data))
    )
    (asserts! (and (>= proficiency-level min-skill-level) (<= proficiency-level max-skill-level)) err-invalid-params)
    (asserts! (and (>= experience-years min-experience-years) (<= experience-years max-experience-years)) err-invalid-params)
    
    (map-set user-skills
      { user-id: user-id, skill-name: skill-name }
      {
        proficiency-level: proficiency-level,
        experience-years: experience-years,
        is-verified: false,
        last-updated: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Post a job (employers only)
(define-public (post-job (title (string-ascii 100)) (description (string-ascii 500)) (required-experience uint) (salary-min uint) (salary-max uint))
  (let
    (
      (caller tx-sender)
      (user-data (unwrap! (map-get? user-addresses { address: caller }) err-not-found))
      (user-id (get user-id user-data))
      (user-profile (unwrap! (map-get? users { user-id: user-id }) err-not-found))
      (job-id (var-get next-job-id))
    )
    (asserts! (is-eq (get profile-type user-profile) "employer") err-unauthorized)
    (asserts! (<= salary-min salary-max) err-invalid-params)
    
    (map-set jobs
      { job-id: job-id }
      {
        employer-id: user-id,
        title: title,
        description: description,
        required-experience: required-experience,
        salary-range-min: salary-min,
        salary-range-max: salary-max,
        is-active: true,
        created-at: stacks-block-height,
        filled-at: none
      }
    )
    
    (var-set next-job-id (+ job-id u1))
    (var-set total-jobs (+ (var-get total-jobs) u1))
    
    (ok job-id)
  )
)

;; Add skill requirement to job
(define-public (add-job-requirement (job-id uint) (skill-name (string-ascii 50)) (min-level uint) (min-experience uint) (is-required bool))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) err-not-found))
      (employer-profile (unwrap! (map-get? users { user-id: (get employer-id job-data) }) err-not-found))
    )
    (asserts! (is-eq (get address employer-profile) caller) err-unauthorized)
    (asserts! (get is-active job-data) err-invalid-params)
    
    (map-set job-requirements
      { job-id: job-id, skill-name: skill-name }
      {
        min-level: min-level,
        min-experience: min-experience,
        is-required: is-required
      }
    )
    
    (ok true)
  )
)

;; Calculate compatibility score between user and job
(define-public (calculate-match-score (user-id uint) (job-id uint))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) err-not-found))
      (user-data (unwrap! (map-get? users { user-id: user-id }) err-not-found))
    )
    (asserts! (get is-active job-data) err-invalid-params)
    (asserts! (is-eq (get profile-type user-data) "job-seeker") err-unauthorized)
    
    (let ((match-score (calculate-compatibility user-id job-id)))
      (if (> match-score u50) ;; Only store matches above 50% compatibility
        (begin
          (map-set job-matches
            { job-id: job-id, user-id: user-id }
            {
              match-score: match-score,
              created-at: stacks-block-height,
              status: "pending"
            }
          )
          (ok match-score)
        )
        (ok match-score)
      )
    )
  )
)

;; Update match status (for employers)
(define-public (update-match-status (job-id uint) (user-id uint) (new-status (string-ascii 20)))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) err-not-found))
      (employer-profile (unwrap! (map-get? users { user-id: (get employer-id job-data) }) err-not-found))
      (existing-match (unwrap! (map-get? job-matches { job-id: job-id, user-id: user-id }) err-not-found))
    )
    (asserts! (is-eq (get address employer-profile) caller) err-unauthorized)
    
    (map-set job-matches
      { job-id: job-id, user-id: user-id }
      (merge existing-match { status: new-status })
    )
    
    ;; Update reputation if hired
    (if (is-eq new-status "hired")
      (begin
        (try! (update-user-reputation user-id u10))
        (try! (update-user-reputation (get employer-id job-data) u5))
        (ok true)
      )
      (ok true)
    )
  )
)

;; Create DAO proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (proposal-type (string-ascii 30)))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? user-addresses { address: caller })) err-unauthorized)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: caller,
        title: title,
        description: description,
        proposal-type: proposal-type,
        votes-for: u0,
        votes-against: u0,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height proposal-duration),
        is-executed: false,
        status: "active"
      }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on DAO proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (caller tx-sender)
      (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
    )
    (asserts! (is-some (map-get? user-addresses { address: caller })) err-unauthorized)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: caller })) err-already-voted)
    (asserts! (and (>= stacks-block-height (get start-block proposal-data)) 
                   (<= stacks-block-height (get end-block proposal-data))) err-proposal-not-active)
    (asserts! (is-eq (get status proposal-data) "active") err-proposal-not-active)
    
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: caller }
      { vote: vote, block-height: stacks-block-height }
    )
    
    (if vote
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal-data { votes-for: (+ (get votes-for proposal-data) u1) })
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal-data { votes-against: (+ (get votes-against proposal-data) u1) })
      )
    )
    
    (ok true)
  )
)

;; read-only functions

(define-read-only (get-user-profile (user-id uint))
  (map-get? users { user-id: user-id })
)

(define-read-only (get-user-by-address (address principal))
  (match (map-get? user-addresses { address: address })
    user-data (map-get? users { user-id: (get user-id user-data) })
    none
  )
)

(define-read-only (get-user-skill (user-id uint) (skill-name (string-ascii 50)))
  (map-get? user-skills { user-id: user-id, skill-name: skill-name })
)

(define-read-only (get-job (job-id uint))
  (map-get? jobs { job-id: job-id })
)

(define-read-only (get-job-requirement (job-id uint) (skill-name (string-ascii 50)))
  (map-get? job-requirements { job-id: job-id, skill-name: skill-name })
)

(define-read-only (get-job-match (job-id uint) (user-id uint))
  (map-get? job-matches { job-id: job-id, user-id: user-id })
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-platform-stats)
  {
    total-users: (var-get total-users),
    total-jobs: (var-get total-jobs),
    dao-treasury: (var-get dao-treasury),
    platform-fee: (var-get platform-fee)
  }
)

;; private functions

(define-private (calculate-compatibility (user-id uint) (job-id uint))
  ;; Simplified matching algorithm - in practice this would be more complex
  (let
    (
      (user-data (unwrap-panic (map-get? users { user-id: user-id })))
      (base-score u60) ;; Base compatibility score
    )
    (+ base-score (get reputation-score user-data))
  )
)

(define-private (update-user-reputation (user-id uint) (points uint))
  (match (map-get? users { user-id: user-id })
    user-data 
    (begin
      (map-set users
        { user-id: user-id }
        (merge user-data 
          { 
            reputation-score: (+ (get reputation-score user-data) points),
            total-matches: (+ (get total-matches user-data) u1)
          }
        )
      )
      (ok true)
    )
    err-not-found
  )
)
