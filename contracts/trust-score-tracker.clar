(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_USER_NOT_FOUND (err u101))
(define-constant ERR_INVALID_SCORE (err u102))
(define-constant ERR_INSUFFICIENT_BALANCE (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_AMOUNT (err u105))

(define-constant MIN_SCORE u0)
(define-constant MAX_SCORE u1000)
(define-constant INITIAL_SCORE u500)
(define-constant STAKE_AMOUNT u1000000)

(define-constant BADGE_NEWCOMER u1)
(define-constant BADGE_TRUSTED u2)
(define-constant BADGE_ELITE u3)
(define-constant BADGE_LEGENDARY u4)
(define-constant BADGE_VETERAN u5)
(define-constant BADGE_ACTIVE u6)
(define-constant BADGE_SOCIAL u7)
(define-constant BADGE_REVIEWER u8)
(define-constant BADGE_VERIFIED u9)
(define-constant BADGE_RELIABLE u10)

(define-constant BLOCKS_PER_MONTH u4320)
(define-constant VETERAN_THRESHOLD (* BLOCKS_PER_MONTH u6))
(define-constant ACTIVE_THRESHOLD u20)
(define-constant SOCIAL_THRESHOLD u50)
(define-constant REVIEWER_THRESHOLD u25)

(define-constant DECAY_RATE u1)
(define-constant DECAY_INTERVAL u1440)
(define-constant MAX_DECAY_AMOUNT u300)

(define-map users principal {
    trust-score: uint,
    total-interactions: uint,
    positive-reviews: uint,
    negative-reviews: uint,
    stake-amount: uint,
    is-verified: bool,
    created-at: uint,
    last-activity: uint
})

(define-map user-interactions {reviewer: principal, reviewee: principal} {
    score-given: uint,
    interaction-type: (string-ascii 20),
    timestamp: uint,
    is-disputed: bool
})

(define-map moderators principal bool)

(define-map score-history uint {
    user: principal,
    old-score: uint,
    new-score: uint,
    change-reason: (string-ascii 30),
    triggered-by: principal,
    timestamp: uint
})

(define-map user-history-count principal uint)

(define-map user-badges principal (list 10 uint))

(define-data-var total-users uint u0)
(define-data-var total-interactions uint u0)
(define-data-var contract-balance uint u0)
(define-data-var next-history-id uint u1)
(define-data-var is-paused bool false)

(define-public (register-user)
    (let ((user tx-sender))
        (asserts! (is-none (map-get? users user)) ERR_ALREADY_EXISTS)
        (map-set users user {
            trust-score: INITIAL_SCORE,
            total-interactions: u0,
            positive-reviews: u0,
            negative-reviews: u0,
            stake-amount: u0,
            is-verified: false,
            created-at: stacks-block-height,
            last-activity: stacks-block-height
        })
        (record-score-change user u0 INITIAL_SCORE "REGISTRATION" user)
        (check-and-award-badges user)
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

(define-public (stake-tokens)
    (let ((user tx-sender)
          (user-data (unwrap! (map-get? users user) ERR_USER_NOT_FOUND)))
        (asserts! (not (var-get is-paused)) ERR_NOT_AUTHORIZED)
        (try! (stx-transfer? STAKE_AMOUNT user (as-contract tx-sender)))
        (map-set users user (merge user-data {
            stake-amount: (+ (get stake-amount user-data) STAKE_AMOUNT),
            is-verified: true,
            last-activity: stacks-block-height
        }))
        (check-and-award-badges user)
        (var-set contract-balance (+ (var-get contract-balance) STAKE_AMOUNT))
        (ok true)
    )
)

(define-public (submit-review (reviewee principal) (score uint) (interaction-type (string-ascii 20)))
    (let ((reviewer tx-sender)
          (reviewer-data (unwrap! (map-get? users reviewer) ERR_USER_NOT_FOUND))
          (reviewee-data (unwrap! (map-get? users reviewee) ERR_USER_NOT_FOUND)))
        (asserts! (not (var-get is-paused)) ERR_NOT_AUTHORIZED)
        (asserts! (and (>= score MIN_SCORE) (<= score MAX_SCORE)) ERR_INVALID_SCORE)
        (asserts! (not (is-eq reviewer reviewee)) ERR_NOT_AUTHORIZED)
        
        (let ((interaction-key {reviewer: reviewer, reviewee: reviewee})
              (new-total-interactions (+ (get total-interactions reviewee-data) u1))
              (is-positive (>= score u600))
              (new-positive (if is-positive (+ (get positive-reviews reviewee-data) u1) (get positive-reviews reviewee-data)))
              (new-negative (if (not is-positive) (+ (get negative-reviews reviewee-data) u1) (get negative-reviews reviewee-data)))
              (current-score (get trust-score reviewee-data))
              (weight (if (get is-verified reviewer-data) u2 u1))
              (score-impact (* (if is-positive u10 (- u0 u10)) weight))
              (new-score (if (>= (+ current-score score-impact) MIN_SCORE)
                           (if (<= (+ current-score score-impact) MAX_SCORE)
                               (+ current-score score-impact)
                               MAX_SCORE)
                           MIN_SCORE)))
            
            (map-set user-interactions interaction-key {
                score-given: score,
                interaction-type: interaction-type,
                timestamp: stacks-block-height,
                is-disputed: false
            })
            
            (map-set users reviewee (merge reviewee-data {
                trust-score: new-score,
                total-interactions: new-total-interactions,
                positive-reviews: new-positive,
                negative-reviews: new-negative,
                last-activity: stacks-block-height
            }))
            
            (update-activity reviewer)
            (record-score-change reviewee current-score new-score "REVIEW" reviewer)
            (check-and-award-badges reviewee)
            (var-set total-interactions (+ (var-get total-interactions) u1))
            (ok new-score)
        )
    )
)

(define-public (dispute-review (reviewer principal) (reviewee principal))
    (let ((disputer tx-sender)
          (interaction-key {reviewer: reviewer, reviewee: reviewee})
          (interaction-data (unwrap! (map-get? user-interactions interaction-key) ERR_USER_NOT_FOUND))
          (disputer-data (unwrap! (map-get? users disputer) ERR_USER_NOT_FOUND)))
        (asserts! (get is-verified disputer-data) ERR_NOT_AUTHORIZED)
        (asserts! (not (get is-disputed interaction-data)) ERR_ALREADY_EXISTS)
        
        (update-activity disputer)
        (map-set user-interactions interaction-key (merge interaction-data {
            is-disputed: true
        }))
        (ok true)
    )
)

(define-public (add-moderator (new-moderator principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (map-set moderators new-moderator true)
        (ok true)
    )
)

(define-public (resolve-dispute (reviewer principal) (reviewee principal) (is-valid bool))
    (let ((moderator tx-sender)
          (interaction-key {reviewer: reviewer, reviewee: reviewee})
          (interaction-data (unwrap! (map-get? user-interactions interaction-key) ERR_USER_NOT_FOUND))
          (reviewee-data (unwrap! (map-get? users reviewee) ERR_USER_NOT_FOUND)))
        (asserts! (default-to false (map-get? moderators moderator)) ERR_NOT_AUTHORIZED)
        (asserts! (get is-disputed interaction-data) ERR_USER_NOT_FOUND)
        
        (if (not is-valid)
            (let ((score-given (get score-given interaction-data))
                  (current-score (get trust-score reviewee-data))
                  (is-positive (>= score-given u600))
                  (revert-impact (* (if is-positive (- u0 u10) u10) u1))
                  (reverted-score (if (>= (+ current-score revert-impact) MIN_SCORE)
                                    (if (<= (+ current-score revert-impact) MAX_SCORE)
                                        (+ current-score revert-impact)
                                        MAX_SCORE)
                                    MIN_SCORE)))
                (map-set users reviewee (merge reviewee-data {
                    trust-score: reverted-score,
                    total-interactions: (- (get total-interactions reviewee-data) u1),
                    positive-reviews: (if is-positive (- (get positive-reviews reviewee-data) u1) (get positive-reviews reviewee-data)),
                    negative-reviews: (if (not is-positive) (- (get negative-reviews reviewee-data) u1) (get negative-reviews reviewee-data))
                }))
                (record-score-change reviewee current-score reverted-score "DISPUTE_REVERSAL" moderator)
                (check-and-award-badges reviewee)
                (map-delete user-interactions interaction-key)
                (ok true)
            )
            (begin
                (map-set user-interactions interaction-key (merge interaction-data {
                    is-disputed: false
                }))
                (ok true)
            )
        )
    )
)

(define-public (withdraw-stake)
    (let ((user tx-sender)
          (user-data (unwrap! (map-get? users user) ERR_USER_NOT_FOUND))
          (stake-amount (get stake-amount user-data)))
        (asserts! (not (var-get is-paused)) ERR_NOT_AUTHORIZED)
        (asserts! (> stake-amount u0) ERR_INSUFFICIENT_BALANCE)
        (asserts! (>= (get trust-score user-data) u700) ERR_NOT_AUTHORIZED)
        
        (try! (as-contract (stx-transfer? stake-amount tx-sender user)))
        (map-set users user (merge user-data {
            stake-amount: u0,
            is-verified: false
        }))
        (var-set contract-balance (- (var-get contract-balance) stake-amount))
        (ok stake-amount)
    )
)

(define-read-only (get-user-profile (user principal))
    (map-get? users user)
)

(define-read-only (get-trust-score (user principal))
    (match (map-get? users user)
        user-data (ok (get trust-score user-data))
        ERR_USER_NOT_FOUND
    )
)

(define-read-only (get-user-stats (user principal))
    (match (map-get? users user)
        user-data (ok {
            trust-score: (get trust-score user-data),
            total-interactions: (get total-interactions user-data),
            positive-reviews: (get positive-reviews user-data),
            negative-reviews: (get negative-reviews user-data),
            is-verified: (get is-verified user-data)
        })
        ERR_USER_NOT_FOUND
    )
)

(define-read-only (get-interaction (reviewer principal) (reviewee principal))
    (map-get? user-interactions {reviewer: reviewer, reviewee: reviewee})
)

(define-read-only (get-contract-stats)
    (ok {
        total-users: (var-get total-users),
        total-interactions: (var-get total-interactions),
        contract-balance: (var-get contract-balance)
    })
)

(define-read-only (is-moderator (user principal))
    (default-to false (map-get? moderators user))
)

(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set is-paused true)
        (ok true)
    )
)

(define-public (resume-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set is-paused false)
        (ok true)
    )
)

(define-read-only (get-paused)
    (ok (var-get is-paused))
)

(define-private (record-score-change (user principal) (old-score uint) (new-score uint) (reason (string-ascii 30)) (triggered-by principal))
    (let ((history-id (var-get next-history-id))
          (current-count (default-to u0 (map-get? user-history-count user))))
        (map-set score-history history-id {
            user: user,
            old-score: old-score,
            new-score: new-score,
            change-reason: reason,
            triggered-by: triggered-by,
            timestamp: stacks-block-height
        })
        (map-set user-history-count user (+ current-count u1))
        (var-set next-history-id (+ history-id u1))
        history-id
    )
)

(define-read-only (get-user-history (user principal) (limit uint) (offset uint))
    (let ((total-count (default-to u0 (map-get? user-history-count user)))
          (start-id (if (>= offset total-count) u0 (- total-count offset)))
          (end-id (if (>= start-id limit) (- start-id limit) u0)))
        (ok {
            total-entries: total-count,
            entries: (fold check-history-entry 
                          (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) 
                          {user: user, start: start-id, end: end-id, results: (list)})
        })
    )
)

(define-read-only (get-score-change (history-id uint))
    (map-get? score-history history-id)
)

(define-read-only (get-user-score-trend (user principal))
    (let ((history-count (default-to u0 (map-get? user-history-count user)))
          (user-data (map-get? users user))
          (current-score (match user-data
                           some-data (get trust-score some-data)
                           INITIAL_SCORE)))
        (ok {
            current-score: current-score,
            total-changes: history-count,
            has-history: (> history-count u0)
        })
    )
)

(define-private (check-history-entry (index uint) (context {user: principal, start: uint, end: uint, results: (list 10 (optional {user: principal, old-score: uint, new-score: uint, change-reason: (string-ascii 30), triggered-by: principal, timestamp: uint}))}))
    (let ((history-id (- (get start context) index))
          (entry (if (and (> history-id (get end context)) (<= history-id (get start context)))
                    (map-get? score-history history-id)
                    none)))
        (if (and (is-some entry) (is-eq (get user (unwrap-panic entry)) (get user context)))
            (merge context {results: (unwrap-panic (as-max-len? (append (get results context) entry) u10))})
            context
        )
    )
)

(define-private (check-and-award-badges (user principal))
    (let ((user-data (unwrap! (map-get? users user) (list)))
          (current-badges (default-to (list) (map-get? user-badges user)))
          (trust-score (get trust-score user-data))
          (interaction-count (get total-interactions user-data))
          (positive-reviews (get positive-reviews user-data))
          (is-verified (get is-verified user-data))
          (account-age (- stacks-block-height (get created-at user-data))))
        (let ((new-badges current-badges))
            (map-set user-badges user new-badges)
            new-badges
        )
    )
)

;; (define-private (check-badge-eligibility (badge-id uint) (context {user-data: {trust-score: uint, total-interactions: uint, positive-reviews: uint, negative-reviews: uint, stake-amount: uint, is-verified: bool, created-at: uint}, badges: (list 10 uint), account-age: uint}))
;; commented out due to syntax error

(define-private (calculate-decay (last-activity uint) (current-score uint))
    (let ((blocks-inactive (- stacks-block-height last-activity))
          (decay-periods (/ blocks-inactive DECAY_INTERVAL))
          (decay-amount (* decay-periods DECAY_RATE)))
        (if (<= decay-amount MAX_DECAY_AMOUNT)
            (if (>= current-score decay-amount)
                (- current-score decay-amount)
                MIN_SCORE)
            (if (>= current-score MAX_DECAY_AMOUNT)
                (- current-score MAX_DECAY_AMOUNT)
                MIN_SCORE)
        )
    )
)

(define-read-only (get-effective-score (user principal))
    (match (map-get? users user)
        user-data 
            (ok (calculate-decay (get last-activity user-data) (get trust-score user-data)))
        ERR_USER_NOT_FOUND
    )
)

(define-read-only (get-decay-info (user principal))
    (match (map-get? users user)
        user-data
            (let ((blocks-inactive (- stacks-block-height (get last-activity user-data)))
                  (decay-periods (/ blocks-inactive DECAY_INTERVAL))
                  (decay-amount (let ((raw-decay (* decay-periods DECAY_RATE)))
                                  (if (<= raw-decay MAX_DECAY_AMOUNT) raw-decay MAX_DECAY_AMOUNT)))
                  (base-score (get trust-score user-data))
                  (effective-score (calculate-decay (get last-activity user-data) base-score)))
                (ok {
                    base-score: base-score,
                    effective-score: effective-score,
                    decay-amount: decay-amount,
                    blocks-inactive: blocks-inactive,
                    last-activity: (get last-activity user-data)
                })
            )
        ERR_USER_NOT_FOUND
    )
)

(define-private (update-activity (user principal))
    (match (map-get? users user)
        user-data
            (begin
                (map-set users user (merge user-data {last-activity: stacks-block-height}))
                true
            )
        false
    )
)

(define-read-only (get-user-badges (user principal))
    (ok (default-to (list) (map-get? user-badges user)))
)

(define-read-only (has-badge (user principal) (badge-id uint))
    (let ((badges (default-to (list) (map-get? user-badges user))))
        (ok (is-some (index-of badges badge-id)))
    )
)

(define-read-only (get-badge-name (badge-id uint))
    (ok (if (is-eq badge-id BADGE_NEWCOMER) "NEWCOMER"
        (if (is-eq badge-id BADGE_TRUSTED) "TRUSTED"
        (if (is-eq badge-id BADGE_ELITE) "ELITE"
        (if (is-eq badge-id BADGE_LEGENDARY) "LEGENDARY"
        (if (is-eq badge-id BADGE_VETERAN) "VETERAN"
        (if (is-eq badge-id BADGE_ACTIVE) "ACTIVE"
        (if (is-eq badge-id BADGE_SOCIAL) "SOCIAL"
        (if (is-eq badge-id BADGE_REVIEWER) "REVIEWER"
        (if (is-eq badge-id BADGE_VERIFIED) "VERIFIED"
        (if (is-eq badge-id BADGE_RELIABLE) "RELIABLE"
        "UNKNOWN")))))))))))
)

(define-read-only (get-user-profile-with-badges (user principal))
    (let ((user-data (map-get? users user))
          (badges (default-to (list) (map-get? user-badges user))))
        (match user-data
            some-data (ok (merge some-data {badges: badges}))
            ERR_USER_NOT_FOUND
        )
    )
)
