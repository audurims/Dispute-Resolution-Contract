(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-state (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-amount (err u106))
(define-constant err-dispute-closed (err u107))
(define-constant err-invalid-evidence (err u108))
(define-constant err-appeal-period-expired (err u109))
(define-constant err-appeal-already-exists (err u110))
(define-constant err-resolution-not-ready (err u111))
(define-constant err-invalid-percentage (err u112))
(define-constant err-settlement-exists (err u113))
(define-constant err-cannot-accept-own (err u114))

(define-data-var next-dispute-id uint u1)
(define-data-var platform-fee-rate uint u250)
(define-data-var min-dispute-amount uint u1000000)
(define-data-var appeal-period-blocks uint u1440)

(define-map disputes
  uint
  {
    plaintiff: principal,
    defendant: principal,
    arbiter: principal,
    amount: uint,
    description: (string-utf8 500),
    status: (string-ascii 20),
    created-at: uint,
    resolved-at: (optional uint),
    winner: (optional principal),
    evidence-count: uint,
    arbiter-fee: uint,
    appeal-deadline: (optional uint),
    appeal-arbiter: (optional principal),
    final: bool
  }
)

(define-map dispute-evidence
  { dispute-id: uint, evidence-id: uint }
  {
    submitter: principal,
    content: (string-utf8 1000),
    submitted-at: uint
  }
)

(define-map arbiter-profiles
  principal
  {
    reputation-score: uint,
    total-disputes: uint,
    successful-resolutions: uint,
    fee-rate: uint,
    active: bool
  }
)

(define-map dispute-votes
  { dispute-id: uint, voter: principal }
  {
    vote: (string-ascii 20),
    reasoning: (string-utf8 300),
    voted-at: uint
  }
)

(define-map dispute-appeals
  uint
  {
    appellant: principal,
    appeal-arbiter: principal,
    appeal-reason: (string-utf8 500),
    appeal-fee: uint,
    appealed-at: uint,
    appeal-status: (string-ascii 20)
  }
)

(define-map settlement-proposals
  uint
  {
    proposer: principal,
    plaintiff-percentage: uint,
    defendant-percentage: uint,
    proposed-at: uint,
    status: (string-ascii 20)
  }
)

(define-map escrow-balances
  uint
  uint
)

(define-public (register-arbiter (fee-rate uint))
  (begin
    (asserts! (> fee-rate u0) err-invalid-amount)
    (asserts! (<= fee-rate u5000) err-invalid-amount)
    (ok (map-set arbiter-profiles tx-sender {
      reputation-score: u100,
      total-disputes: u0,
      successful-resolutions: u0,
      fee-rate: fee-rate,
      active: true
    }))
  )
)

(define-read-only (get-dispute-summary (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute
    (let
      (
        (escrow (default-to u0 (map-get? escrow-balances dispute-id)))
        (appeal (map-get? dispute-appeals dispute-id))
        (settlement (map-get? settlement-proposals dispute-id))
        (appeal-deadline (get appeal-deadline dispute))
        (finalization-ready (match appeal-deadline
                              deadline (or (> stacks-block-height deadline)
                                           (get final dispute))
                              false))
        (has-appeal (match appeal a true false))
        (settlement-status (match settlement s (some (get status s)) none))
        (platform-fee (/ (* (get amount dispute) (var-get platform-fee-rate)) u10000))
        (arbiter-fee (get arbiter-fee dispute))
      )
      (ok {
        status: (get status dispute),
        plaintiff: (get plaintiff dispute),
        defendant: (get defendant dispute),
        arbiter: (get arbiter dispute),
        amount: (get amount dispute),
        escrow-balance: escrow,
        arbiter-fee: arbiter-fee,
        platform-fee: platform-fee,
        evidence-count: (get evidence-count dispute),
        created-at: (get created-at dispute),
        resolved-at: (get resolved-at dispute),
        winner: (get winner dispute),
        appeal-deadline: appeal-deadline,
        has-appeal: has-appeal,
        settlement-status: settlement-status,
        is-final: (get final dispute),
        finalization-ready: finalization-ready
      })
    )
    err-not-found
  )
)

(define-public (create-dispute 
  (defendant principal) 
  (arbiter principal) 
  (amount uint) 
  (description (string-utf8 500)))
  (let
    (
      (dispute-id (var-get next-dispute-id))
      (arbiter-profile (unwrap! (map-get? arbiter-profiles arbiter) err-not-found))
      (arbiter-fee (/ (* amount (get fee-rate arbiter-profile)) u10000))
      (total-required (+ amount arbiter-fee))
    )
    (asserts! (>= amount (var-get min-dispute-amount)) err-invalid-amount)
    (asserts! (not (is-eq tx-sender defendant)) err-unauthorized)
    (asserts! (get active arbiter-profile) err-unauthorized)
    (try! (stx-transfer? total-required tx-sender (as-contract tx-sender)))
    (map-set disputes dispute-id {
      plaintiff: tx-sender,
      defendant: defendant,
      arbiter: arbiter,
      amount: amount,
      description: description,
      status: "open",
      created-at: stacks-block-height,
      resolved-at: none,
      winner: none,
      evidence-count: u0,
      arbiter-fee: arbiter-fee,
      appeal-deadline: none,
      appeal-arbiter: none,
      final: false
    })
    (map-set escrow-balances dispute-id total-required)
    (var-set next-dispute-id (+ dispute-id u1))
    (ok dispute-id)
  )
)

(define-public (top-up-dispute (dispute-id uint) (additional uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (arbiter-profile (unwrap! (map-get? arbiter-profiles (get arbiter dispute)) err-not-found))
      (current-amount (get amount dispute))
      (current-arbiter-fee (get arbiter-fee dispute))
      (additional-fee (/ (* additional (get fee-rate arbiter-profile)) u10000))
      (total-required (+ additional additional-fee))
      (new-amount (+ current-amount additional))
      (new-arbiter-fee (+ current-arbiter-fee additional-fee))
      (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
      (new-escrow (+ escrow-amount total-required))
    )
    (asserts! (is-eq tx-sender (get plaintiff dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (> additional u0) err-invalid-amount)
    (asserts! (get active arbiter-profile) err-unauthorized)
    (try! (stx-transfer? total-required tx-sender (as-contract tx-sender)))
    (map-set disputes dispute-id
      (merge dispute {
        amount: new-amount,
        arbiter-fee: new-arbiter-fee
      })
    )
    (map-set escrow-balances dispute-id new-escrow)
    (ok new-amount)
  )
)

(define-public (submit-evidence 
  (dispute-id uint) 
  (content (string-utf8 1000)))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (evidence-id (+ (get evidence-count dispute) u1))
    )
    (asserts! (or (is-eq tx-sender (get plaintiff dispute))
                  (is-eq tx-sender (get defendant dispute))
                  (is-eq tx-sender (get arbiter dispute))) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-dispute-closed)
    (asserts! (> (len content) u0) err-invalid-evidence)
    (map-set dispute-evidence 
      { dispute-id: dispute-id, evidence-id: evidence-id }
      {
        submitter: tx-sender,
        content: content,
        submitted-at: stacks-block-height
      }
    )
    (map-set disputes dispute-id 
      (merge dispute { evidence-count: evidence-id }))
    (ok evidence-id)
  )
)

(define-public (vote-on-dispute 
  (dispute-id uint) 
  (vote (string-ascii 20)) 
  (reasoning (string-utf8 300)))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get arbiter dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-dispute-closed)
    (asserts! (or (is-eq vote "plaintiff") (is-eq vote "defendant")) err-unauthorized)
    (map-set dispute-votes 
      { dispute-id: dispute-id, voter: tx-sender }
      {
        vote: vote,
        reasoning: reasoning,
        voted-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (resolve-dispute (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (vote-data (unwrap! (map-get? dispute-votes 
        { dispute-id: dispute-id, voter: (get arbiter dispute) }) err-not-found))
      (winner (if (is-eq (get vote vote-data) "plaintiff") 
                  (get plaintiff dispute) 
                  (get defendant dispute)))
      (appeal-deadline (+ stacks-block-height (var-get appeal-period-blocks)))
    )
    (asserts! (is-eq tx-sender (get arbiter dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-dispute-closed)
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "pending-finalization", 
        resolved-at: (some stacks-block-height),
        winner: (some winner),
        appeal-deadline: (some appeal-deadline),
        final: false
      }))
    (ok winner)
  )
)

(define-private (update-arbiter-stats (arbiter principal))
  (let
    (
      (profile (unwrap-panic (map-get? arbiter-profiles arbiter)))
      (new-total (+ (get total-disputes profile) u1))
      (new-successful (+ (get successful-resolutions profile) u1))
      (new-score (calculate-reputation-score new-successful new-total))
    )
    (map-set arbiter-profiles arbiter
      (merge profile {
        total-disputes: new-total,
        successful-resolutions: new-successful,
        reputation-score: new-score
      })
    )
  )
)

(define-private (calculate-reputation-score (successful uint) (total uint))
  (if (is-eq total u0)
    u100
    (+ u50 (/ (* successful u50) total))
  )
)

(define-public (cancel-dispute (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get plaintiff dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-dispute-closed)
    (asserts! (is-eq (get evidence-count dispute) u0) err-unauthorized)
    (try! (as-contract (stx-transfer? escrow-amount tx-sender (get plaintiff dispute))))
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "cancelled", 
        resolved-at: (some stacks-block-height)
      }))
    (map-delete escrow-balances dispute-id)
    (ok true)
  )
)

(define-public (withdraw-as-defendant (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get defendant dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-dispute-closed)
    (asserts! (>= (get evidence-count dispute) u1) err-unauthorized)
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "defendant-withdrew", 
        resolved-at: (some stacks-block-height),
        winner: (some (get plaintiff dispute))
      }))
    (let
      (
        (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
        (arbiter-fee (get arbiter-fee dispute))
        (dispute-amount (get amount dispute))
        (platform-fee (/ (* dispute-amount (var-get platform-fee-rate)) u10000))
        (winner-amount (- dispute-amount platform-fee))
      )
      (try! (as-contract (stx-transfer? winner-amount tx-sender (get plaintiff dispute))))
      (try! (as-contract (stx-transfer? arbiter-fee tx-sender (get arbiter dispute))))
      (try! (as-contract (stx-transfer? platform-fee tx-sender contract-owner)))
      (map-delete escrow-balances dispute-id)
      (update-arbiter-stats (get arbiter dispute))
      (ok true)
    )
  )
)

(define-public (set-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u1000) err-invalid-amount)
    (ok (var-set platform-fee-rate new-rate))
  )
)

(define-public (set-min-dispute-amount (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-amount u0) err-invalid-amount)
    (ok (var-set min-dispute-amount new-amount))
  )
)

(define-public (deactivate-arbiter)
  (let
    (
      (profile (unwrap! (map-get? arbiter-profiles tx-sender) err-not-found))
    )
    (ok (map-set arbiter-profiles tx-sender
      (merge profile { active: false })
    ))
  )
)

(define-public (reactivate-arbiter)
  (let
    (
      (profile (unwrap! (map-get? arbiter-profiles tx-sender) err-not-found))
    )
    (ok (map-set arbiter-profiles tx-sender
      (merge profile { active: true })
    ))
  )
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

(define-read-only (get-dispute-evidence (dispute-id uint) (evidence-id uint))
  (map-get? dispute-evidence { dispute-id: dispute-id, evidence-id: evidence-id })
)

(define-read-only (get-arbiter-profile (arbiter principal))
  (map-get? arbiter-profiles arbiter)
)

(define-read-only (get-dispute-vote (dispute-id uint) (voter principal))
  (map-get? dispute-votes { dispute-id: dispute-id, voter: voter })
)

(define-read-only (get-escrow-balance (dispute-id uint))
  (map-get? escrow-balances dispute-id)
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

(define-read-only (get-min-dispute-amount)
  (var-get min-dispute-amount)
)

(define-read-only (get-next-dispute-id)
  (var-get next-dispute-id)
)

(define-read-only (calculate-total-cost (amount uint) (arbiter principal))
  (let
    (
      (arbiter-profile (unwrap! (map-get? arbiter-profiles arbiter) err-not-found))
      (arbiter-fee (/ (* amount (get fee-rate arbiter-profile)) u10000))
    )
    (ok (+ amount arbiter-fee))
  )
)

(define-read-only (get-dispute-status (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute (ok (get status dispute))
    err-not-found
  )
)

(define-read-only (is-dispute-participant (dispute-id uint) (user principal))
  (match (map-get? disputes dispute-id)
    dispute (ok (or (is-eq user (get plaintiff dispute))
                    (is-eq user (get defendant dispute))
                    (is-eq user (get arbiter dispute))))
    (ok false)
  )
)

(define-read-only (get-active-disputes-count)
  (let
    (
      (current-id (var-get next-dispute-id))
    )
    (fold count-active-disputes (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) u0)
  )
)

(define-private (count-active-disputes (dispute-id uint) (count uint))
  (match (map-get? disputes dispute-id)
    dispute (if (is-eq (get status dispute) "open") (+ count u1) count)
    count
  )
)

(define-read-only (get-arbiter-stats (arbiter principal))
  (match (map-get? arbiter-profiles arbiter)
    profile 
    (ok {
      reputation-score: (get reputation-score profile),
      total-disputes: (get total-disputes profile),
      successful-resolutions: (get successful-resolutions profile),
      success-rate: (if (is-eq (get total-disputes profile) u0) 
                       u0 
                       (/ (* (get successful-resolutions profile) u100) (get total-disputes profile))),
      fee-rate: (get fee-rate profile),
      active: (get active profile)
    })
    err-not-found
  )
)

(define-public (emergency-withdraw (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> (- stacks-block-height (get created-at dispute)) u144000) err-unauthorized)
    (try! (as-contract (stx-transfer? escrow-amount tx-sender (get plaintiff dispute))))
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "emergency-withdrawn", 
        resolved-at: (some stacks-block-height)
      }))
    (map-delete escrow-balances dispute-id)
    (ok true)
  )
)

(define-public (appeal-dispute 
  (dispute-id uint) 
  (appeal-arbiter principal) 
  (appeal-reason (string-utf8 500)))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (appeal-deadline (unwrap! (get appeal-deadline dispute) err-invalid-state))
      (arbiter-profile (unwrap! (map-get? arbiter-profiles appeal-arbiter) err-not-found))
      (appeal-fee (/ (* (get amount dispute) (get fee-rate arbiter-profile)) u10000))
    )
    (asserts! (or (is-eq tx-sender (get plaintiff dispute))
                  (is-eq tx-sender (get defendant dispute))) err-unauthorized)
    (asserts! (is-eq (get status dispute) "pending-finalization") err-invalid-state)
    (asserts! (<= stacks-block-height appeal-deadline) err-appeal-period-expired)
    (asserts! (is-none (map-get? dispute-appeals dispute-id)) err-appeal-already-exists)
    (asserts! (get active arbiter-profile) err-unauthorized)
    (asserts! (not (is-eq appeal-arbiter (get arbiter dispute))) err-unauthorized)
    (try! (stx-transfer? appeal-fee tx-sender (as-contract tx-sender)))
    (map-set dispute-appeals dispute-id {
      appellant: tx-sender,
      appeal-arbiter: appeal-arbiter,
      appeal-reason: appeal-reason,
      appeal-fee: appeal-fee,
      appealed-at: stacks-block-height,
      appeal-status: "pending"
    })
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "appealed",
        appeal-arbiter: (some appeal-arbiter)
      }))
    (ok true)
  )
)

(define-public (resolve-appeal (dispute-id uint) (uphold-original bool))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (appeal (unwrap! (map-get? dispute-appeals dispute-id) err-not-found))
      (original-winner (unwrap! (get winner dispute) err-not-found))
      (final-winner (if uphold-original 
                        original-winner
                        (if (is-eq original-winner (get plaintiff dispute))
                            (get defendant dispute)
                            (get plaintiff dispute))))
    )
    (asserts! (is-eq tx-sender (get appeal-arbiter appeal)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "appealed") err-invalid-state)
    (map-set dispute-appeals dispute-id
      (merge appeal { appeal-status: (if uphold-original "upheld" "overturned") }))
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "appeal-resolved",
        winner: (some final-winner),
        final: true
      }))
    (update-arbiter-stats (get appeal-arbiter appeal))
    (ok final-winner)
  )
)

(define-public (finalize-dispute (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (appeal-deadline (unwrap! (get appeal-deadline dispute) err-not-found))
      (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
      (arbiter-fee (get arbiter-fee dispute))
      (dispute-amount (get amount dispute))
      (platform-fee (/ (* dispute-amount (var-get platform-fee-rate)) u10000))
      (winner-amount (- dispute-amount platform-fee))
      (winner (unwrap! (get winner dispute) err-not-found))
      (appeal-fee-refund (match (map-get? dispute-appeals dispute-id)
                           appeal (get appeal-fee appeal)
                           u0))
      (total-winner-amount (+ winner-amount appeal-fee-refund))
    )
    (asserts! (or (is-eq (get status dispute) "pending-finalization")
                  (is-eq (get status dispute) "appeal-resolved")) err-invalid-state)
    (asserts! (or (> stacks-block-height appeal-deadline)
                  (get final dispute)) err-resolution-not-ready)
    (try! (as-contract (stx-transfer? total-winner-amount tx-sender winner)))
    (try! (as-contract (stx-transfer? arbiter-fee tx-sender (get arbiter dispute))))
    (match (get appeal-arbiter dispute)
      appeal-arbiter (try! (as-contract (stx-transfer? (get appeal-fee (unwrap-panic (map-get? dispute-appeals dispute-id))) tx-sender appeal-arbiter)))
      true)
    (try! (as-contract (stx-transfer? platform-fee tx-sender contract-owner)))
    (map-set disputes dispute-id 
      (merge dispute { 
        status: "finalized",
        final: true
      }))
    (map-delete escrow-balances dispute-id)
    (update-arbiter-stats (get arbiter dispute))
    (ok winner)
  )
)

(define-public (set-appeal-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-amount)
    (ok (var-set appeal-period-blocks new-period))
  )
)

(define-read-only (get-dispute-appeal (dispute-id uint))
  (map-get? dispute-appeals dispute-id)
)

(define-read-only (get-appeal-period)
  (var-get appeal-period-blocks)
)

(define-read-only (can-appeal (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute 
    (match (get appeal-deadline dispute)
      deadline (and (is-eq (get status dispute) "pending-finalization")
                    (<= stacks-block-height deadline)
                    (is-none (map-get? dispute-appeals dispute-id)))
      false)
    false
  )
)

(define-read-only (get-appeal-deadline (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute (get appeal-deadline dispute)
    none
  )
)

(define-read-only (is-finalization-ready (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute 
    (match (get appeal-deadline dispute)
      deadline (or (> stacks-block-height deadline)
                   (get final dispute))
      false)
    false
  )
)

(define-public (propose-settlement 
  (dispute-id uint) 
  (plaintiff-percentage uint) 
  (defendant-percentage uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get plaintiff dispute))
                  (is-eq tx-sender (get defendant dispute))) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (is-eq (+ plaintiff-percentage defendant-percentage) u10000) err-invalid-percentage)
    (asserts! (<= plaintiff-percentage u10000) err-invalid-percentage)
    (asserts! (<= defendant-percentage u10000) err-invalid-percentage)
    (match (map-get? settlement-proposals dispute-id)
      existing-proposal (asserts! (is-eq (get status existing-proposal) "rejected") err-settlement-exists)
      true)
    (map-set settlement-proposals dispute-id {
      proposer: tx-sender,
      plaintiff-percentage: plaintiff-percentage,
      defendant-percentage: defendant-percentage,
      proposed-at: stacks-block-height,
      status: "pending"
    })
    (ok true)
  )
)

(define-public (accept-settlement (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (proposal (unwrap! (map-get? settlement-proposals dispute-id) err-not-found))
      (escrow-amount (unwrap! (map-get? escrow-balances dispute-id) err-not-found))
      (dispute-amount (get amount dispute))
      (arbiter-fee (get arbiter-fee dispute))
      (platform-fee (/ (* dispute-amount (var-get platform-fee-rate)) u10000))
      (remaining-amount (- escrow-amount arbiter-fee))
      (net-amount (- remaining-amount platform-fee))
      (plaintiff-amount (/ (* net-amount (get plaintiff-percentage proposal)) u10000))
      (defendant-amount (/ (* net-amount (get defendant-percentage proposal)) u10000))
    )
    (asserts! (or (is-eq tx-sender (get plaintiff dispute))
                  (is-eq tx-sender (get defendant dispute))) err-unauthorized)
    (asserts! (not (is-eq tx-sender (get proposer proposal))) err-cannot-accept-own)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (is-eq (get status proposal) "pending") err-invalid-state)
    (try! (as-contract (stx-transfer? plaintiff-amount tx-sender (get plaintiff dispute))))
    (try! (as-contract (stx-transfer? defendant-amount tx-sender (get defendant dispute))))
    (try! (as-contract (stx-transfer? arbiter-fee tx-sender (get arbiter dispute))))
    (try! (as-contract (stx-transfer? platform-fee tx-sender contract-owner)))
    (map-set settlement-proposals dispute-id
      (merge proposal { status: "accepted" }))
    (map-set disputes dispute-id
      (merge dispute {
        status: "settled",
        resolved-at: (some stacks-block-height),
        final: true
      }))
    (map-delete escrow-balances dispute-id)
    (update-arbiter-stats (get arbiter dispute))
    (ok true)
  )
)

(define-public (reject-settlement (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (proposal (unwrap! (map-get? settlement-proposals dispute-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get plaintiff dispute))
                  (is-eq tx-sender (get defendant dispute))) err-unauthorized)
    (asserts! (not (is-eq tx-sender (get proposer proposal))) err-cannot-accept-own)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (is-eq (get status proposal) "pending") err-invalid-state)
    (map-set settlement-proposals dispute-id
      (merge proposal { status: "rejected" }))
    (ok true)
  )
)

(define-public (withdraw-settlement (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (proposal (unwrap! (map-get? settlement-proposals dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get proposer proposal)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (is-eq (get status proposal) "pending") err-invalid-state)
    (map-set settlement-proposals dispute-id
      (merge proposal { status: "withdrawn" }))
    (ok true)
  )
)

(define-read-only (get-settlement-proposal (dispute-id uint))
  (map-get? settlement-proposals dispute-id)
)

(define-read-only (has-pending-settlement (dispute-id uint))
  (match (map-get? settlement-proposals dispute-id)
    proposal (is-eq (get status proposal) "pending")
    false
  )
)

(define-read-only (calculate-settlement-amounts (dispute-id uint))
  (match (map-get? disputes dispute-id)
    dispute
    (match (map-get? settlement-proposals dispute-id)
      proposal
      (let
        (
          (escrow-amount (default-to u0 (map-get? escrow-balances dispute-id)))
          (dispute-amount (get amount dispute))
          (arbiter-fee (get arbiter-fee dispute))
          (platform-fee (/ (* dispute-amount (var-get platform-fee-rate)) u10000))
          (remaining-amount (- escrow-amount arbiter-fee))
          (net-amount (- remaining-amount platform-fee))
          (plaintiff-amount (/ (* net-amount (get plaintiff-percentage proposal)) u10000))
          (defendant-amount (/ (* net-amount (get defendant-percentage proposal)) u10000))
        )
        (ok {
          plaintiff-receives: plaintiff-amount,
          defendant-receives: defendant-amount,
          arbiter-fee: arbiter-fee,
          platform-fee: platform-fee
        })
      )
      err-not-found
    )
    err-not-found
  )
)

(define-public (transfer-arbitration (dispute-id uint) (new-arbiter principal))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (new-profile (unwrap! (map-get? arbiter-profiles new-arbiter) err-not-found))
    )
    (asserts! (is-eq tx-sender (get arbiter dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) "open") err-invalid-state)
    (asserts! (get active new-profile) err-unauthorized)
    (asserts! (not (is-eq new-arbiter tx-sender)) err-invalid-state)
    (map-set disputes dispute-id
      (merge dispute { arbiter: new-arbiter })
    )
    (ok true)
  )
)
