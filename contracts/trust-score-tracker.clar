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

(define-map users principal {
    trust-score: uint,
    total-interactions: uint,
    positive-reviews: uint,
    negative-reviews: uint,
    stake-amount: uint,
    is-verified: bool,
    created-at: uint
})

(define-map user-interactions {reviewer: principal, reviewee: principal} {
    score-given: uint,
    interaction-type: (string-ascii 20),
    timestamp: uint,
    is-disputed: bool
})

(define-map moderators principal bool)

(define-data-var total-users uint u0)
(define-data-var total-interactions uint u0)
(define-data-var contract-balance uint u0)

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
            created-at: stacks-block-height
        })
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

(define-public (stake-tokens)
    (let ((user tx-sender)
          (user-data (unwrap! (map-get? users user) ERR_USER_NOT_FOUND)))
        (try! (stx-transfer? STAKE_AMOUNT user (as-contract tx-sender)))
        (map-set users user (merge user-data {
            stake-amount: (+ (get stake-amount user-data) STAKE_AMOUNT),
            is-verified: true
        }))
        (var-set contract-balance (+ (var-get contract-balance) STAKE_AMOUNT))
        (ok true)
    )
)

(define-public (submit-review (reviewee principal) (score uint) (interaction-type (string-ascii 20)))
    (let ((reviewer tx-sender)
          (reviewer-data (unwrap! (map-get? users reviewer) ERR_USER_NOT_FOUND))
          (reviewee-data (unwrap! (map-get? users reviewee) ERR_USER_NOT_FOUND)))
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
                negative-reviews: new-negative
            }))
            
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

;; (define-read-only (calculate-reputation-tier (user principal))
;;     (match (map-get? users user)
;;         user-data
;;             (let ((score (get trust-score user-data)))
;;                 (ok (if (>= score u900) "EXCELLENT"
;;                     (if (>= score u750) "VERY_GOOD"
;;                     (if (>= score u600) "GOOD"
;;                     (if (>= score u400) "FAIR"
;;                     (if (>= score u200) "POOR"
;;                     "VERY_POOR"))))))
;;         ERR_USER_NOT_FOUND
;;     )
;; )


(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_ESCROW_NOT_FOUND (err u201))
(define-constant ERR_ESCROW_ALREADY_RELEASED (err u202))
(define-constant ERR_INSUFFICIENT_TRUST (err u203))
(define-constant ERR_INVALID_AMOUNT (err u204))
(define-constant ERR_ESCROW_EXPIRED (err u205))

(define-constant TRUST_THRESHOLD u600)
(define-constant BLOCKS_PER_DAY u144)

(define-map escrows uint {
    payer: principal,
    payee: principal,
    amount: uint,
    required-trust-score: uint,
    expiry-block: uint,
    is-released: bool,
    created-at: uint
})

(define-data-var next-escrow-id uint u1)

(define-public (create-escrow (payee principal) (amount uint) (required-trust-score uint) (duration-days uint))
    (let ((escrow-id (var-get next-escrow-id))
          (expiry-block (+ stacks-block-height (* duration-days BLOCKS_PER_DAY))))
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (>= required-trust-score TRUST_THRESHOLD) ERR_INSUFFICIENT_TRUST)
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (map-set escrows escrow-id {
            payer: tx-sender,
            payee: payee,
            amount: amount,
            required-trust-score: required-trust-score,
            expiry-block: expiry-block,
            is-released: false,
            created-at: stacks-block-height
        })
        (var-set next-escrow-id (+ escrow-id u1))
        (ok escrow-id)
    )
)

(define-public (release-escrow (escrow-id uint))
    (let ((escrow-data (unwrap! (map-get? escrows escrow-id) ERR_ESCROW_NOT_FOUND)))
        (asserts! (not (get is-released escrow-data)) ERR_ESCROW_ALREADY_RELEASED)
        (asserts! (< stacks-block-height (get expiry-block escrow-data)) ERR_ESCROW_EXPIRED)
        (asserts! (or (is-eq tx-sender (get payer escrow-data)) (is-eq tx-sender (get payee escrow-data))) ERR_NOT_AUTHORIZED)
        (let ((payee-trust-score (unwrap! (contract-call? .trust-score-tracker get-trust-score (get payee escrow-data)) ERR_INSUFFICIENT_TRUST)))
            (asserts! (>= payee-trust-score (get required-trust-score escrow-data)) ERR_INSUFFICIENT_TRUST)
            (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payee escrow-data))))
            (map-set escrows escrow-id (merge escrow-data {is-released: true}))
            (ok (get amount escrow-data))
        )
    )
)

(define-public (refund-escrow (escrow-id uint))
    (let ((escrow-data (unwrap! (map-get? escrows escrow-id) ERR_ESCROW_NOT_FOUND)))
        (asserts! (not (get is-released escrow-data)) ERR_ESCROW_ALREADY_RELEASED)
        (asserts! (>= stacks-block-height (get expiry-block escrow-data)) ERR_ESCROW_EXPIRED)
        (asserts! (is-eq tx-sender (get payer escrow-data)) ERR_NOT_AUTHORIZED)
        (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payer escrow-data))))
        (map-set escrows escrow-id (merge escrow-data {is-released: true}))
        (ok (get amount escrow-data))
    )
)

(define-read-only (get-escrow (escrow-id uint))
    (map-get? escrows escrow-id)
)

(define-read-only (get-escrow-status (escrow-id uint))
    (match (map-get? escrows escrow-id)
        escrow-data (ok {
            is-released: (get is-released escrow-data),
            is-expired: (>= stacks-block-height (get expiry-block escrow-data)),
            blocks-remaining: (if (>= stacks-block-height (get expiry-block escrow-data)) 
                                u0 
                                (- (get expiry-block escrow-data) stacks-block-height))
        })
        ERR_ESCROW_NOT_FOUND
    )
)

(define-read-only (check-release-eligibility (escrow-id uint))
    (match (map-get? escrows escrow-id)
        escrow-data
            (let ((payee-trust-result (contract-call? .trust-score-tracker get-trust-score (get payee escrow-data))))
                (match payee-trust-result
                    trust-score (ok {
                        meets-trust-requirement: (>= trust-score (get required-trust-score escrow-data)),
                        current-trust-score: trust-score,
                        required-trust-score: (get required-trust-score escrow-data),
                        is-expired: (>= stacks-block-height (get expiry-block escrow-data))
                    })
                    error-value (err error-value)
                )
            )
        ERR_ESCROW_NOT_FOUND
    )
)
