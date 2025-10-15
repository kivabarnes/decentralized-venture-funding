;; Milestone Payment System Contract
;; Manages milestone-based fund releases for venture funding
;; with investor voting and transparent progress tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-AMOUNT (err u201))
(define-constant ERR-MILESTONE-NOT-FOUND (err u202))
(define-constant ERR-ALREADY-VOTED (err u203))
(define-constant ERR-VOTING-CLOSED (err u204))
(define-constant ERR-MILESTONE-NOT-ACTIVE (err u205))
(define-constant ERR-INSUFFICIENT-APPROVAL (err u206))
(define-constant ERR-ALREADY-RELEASED (err u207))
(define-constant ERR-NO-STAKE (err u208))
(define-constant APPROVAL-THRESHOLD u6700) ;; 67% approval required
(define-constant VOTING-PERIOD u144) ;; ~24 hours in blocks

;; Data Variables
(define-data-var next-milestone-id uint u1)
(define-data-var total-milestones uint u0)
(define-data-var total-funds-released uint u0)

;; Data Maps
(define-map milestones uint {
    funding-round-id: uint,
    startup-principal: principal,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    target-amount: uint,
    completion-deadline: uint,
    evidence-hash: (buff 32),
    is-completed: bool,
    is-approved: bool,
    is-released: bool,
    submission-time: uint,
    voting-start: uint,
    voting-end: uint,
    total-votes: uint,
    approval-votes: uint,
    total-voting-power: uint
})

(define-map milestone-votes { milestone-id: uint, voter: principal } {
    vote: bool,
    voting-power: uint,
    vote-time: uint
})

(define-map startup-milestones principal {
    active-milestones: uint,
    completed-milestones: uint,
    total-received: uint,
    success-rate: uint,
    last-milestone-time: uint
})

(define-map investor-voting-power { round-id: uint, investor: principal } {
    stake-amount: uint,
    voting-power: uint,
    total-votes-cast: uint,
    participation-rate: uint
})

(define-map milestone-metrics uint {
    financial-impact: uint,
    timeline-adherence: uint,
    quality-score: uint,
    community-feedback: uint,
    risk-assessment: uint,
    updated-time: uint
})

(define-map equity-distributions { round-id: uint, investor: principal } {
    total-equity: uint,
    released-equity: uint,
    pending-equity: uint,
    last-distribution: uint
})

;; Public Functions

;; Create a new milestone for a funding round
(define-public (create-milestone 
    (funding-round-id uint)
    (title (string-ascii 200))
    (description (string-ascii 1000))
    (target-amount uint)
    (completion-deadline uint)
)
    (let (
        (milestone-id (var-get next-milestone-id))
        (current-time u1000)
    )
        (asserts! (> target-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> completion-deadline current-time) ERR-INVALID-AMOUNT)
        
        ;; Store the milestone
        (map-set milestones milestone-id {
            funding-round-id: funding-round-id,
            startup-principal: tx-sender,
            title: title,
            description: description,
            target-amount: target-amount,
            completion-deadline: completion-deadline,
            evidence-hash: 0x00,
            is-completed: false,
            is-approved: false,
            is-released: false,
            submission-time: current-time,
            voting-start: u0,
            voting-end: u0,
            total-votes: u0,
            approval-votes: u0,
            total-voting-power: u0
        })
        
        ;; Update startup milestone tracking
        (match (map-get? startup-milestones tx-sender)
            existing-data (map-set startup-milestones tx-sender
                (merge existing-data {
                    active-milestones: (+ (get active-milestones existing-data) u1)
                })
            )
            (map-set startup-milestones tx-sender {
                active-milestones: u1,
                completed-milestones: u0,
                total-received: u0,
                success-rate: u0,
                last-milestone-time: current-time
            })
        )
        
        ;; Update counters
        (var-set next-milestone-id (+ milestone-id u1))
        (var-set total-milestones (+ (var-get total-milestones) u1))
        
        (ok milestone-id)
    )
)

;; Submit milestone completion evidence
(define-public (submit-milestone-proof 
    (milestone-id uint)
    (evidence-hash (buff 32))
    (financial-impact uint)
    (timeline-adherence uint)
    (quality-score uint)
)
    (let (
        (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-MILESTONE-NOT-FOUND))
        (current-time u1000)
    )
        (asserts! (is-eq tx-sender (get startup-principal milestone-data)) ERR-NOT-AUTHORIZED)
        (asserts! (not (get is-completed milestone-data)) ERR-ALREADY-RELEASED)
        (asserts! (<= current-time (get completion-deadline milestone-data)) ERR-VOTING-CLOSED)
        
        ;; Store milestone metrics
        (map-set milestone-metrics milestone-id {
            financial-impact: financial-impact,
            timeline-adherence: timeline-adherence,
            quality-score: quality-score,
            community-feedback: u0,
            risk-assessment: u0,
            updated-time: current-time
        })
        
        ;; Update milestone with evidence and start voting
        (map-set milestones milestone-id
            (merge milestone-data {
                evidence-hash: evidence-hash,
                is-completed: true,
                voting-start: current-time,
                voting-end: (+ current-time (* VOTING-PERIOD u600)) ;; ~24 hours
            })
        )
        
        (ok true)
    )
)

;; Vote on milestone completion (investors only)
(define-public (vote-on-milestone 
    (milestone-id uint)
    (funding-round-id uint)
    (approve bool)
)
    (let (
        (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-MILESTONE-NOT-FOUND))
        (current-time u1000)
        (vote-key { milestone-id: milestone-id, voter: tx-sender })
        (voting-power-key { round-id: funding-round-id, investor: tx-sender })
    )
        ;; Get investor's voting power based on their stake
        (let (
            (voting-power-data (unwrap! (map-get? investor-voting-power voting-power-key) ERR-NO-STAKE))
            (voter-power (get voting-power voting-power-data))
        )
            ;; Validation checks
            (asserts! (get is-completed milestone-data) ERR-MILESTONE-NOT-ACTIVE)
            (asserts! (and (> current-time (get voting-start milestone-data))
                          (< current-time (get voting-end milestone-data))) ERR-VOTING-CLOSED)
            (asserts! (is-none (map-get? milestone-votes vote-key)) ERR-ALREADY-VOTED)
            (asserts! (> voter-power u0) ERR-NO-STAKE)
            
            ;; Record the vote
            (map-set milestone-votes vote-key {
                vote: approve,
                voting-power: voter-power,
                vote-time: current-time
            })
            
            ;; Update milestone vote tallies
            (map-set milestones milestone-id
                (merge milestone-data {
                    total-votes: (+ (get total-votes milestone-data) u1),
                    approval-votes: (if approve 
                                      (+ (get approval-votes milestone-data) u1)
                                      (get approval-votes milestone-data)),
                    total-voting-power: (+ (get total-voting-power milestone-data) voter-power)
                })
            )
            
            ;; Update investor voting participation
            (map-set investor-voting-power voting-power-key
                (merge voting-power-data {
                    total-votes-cast: (+ (get total-votes-cast voting-power-data) u1)
                })
            )
            
            (ok true)
        )
    )
)

;; Release milestone payment after successful voting
(define-public (release-milestone-payment (milestone-id uint))
    (let (
        (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-MILESTONE-NOT-FOUND))
        (current-time u1000)
    )
        (asserts! (get is-completed milestone-data) ERR-MILESTONE-NOT-ACTIVE)
        (asserts! (not (get is-released milestone-data)) ERR-ALREADY-RELEASED)
        (asserts! (> current-time (get voting-end milestone-data)) ERR-VOTING-CLOSED)
        
        ;; Calculate approval percentage
        (let (
            (approval-percentage (if (> (get total-voting-power milestone-data) u0)
                                   (/ (* (get approval-votes milestone-data) u10000) 
                                      (get total-votes milestone-data))
                                   u0))
        )
            (asserts! (>= approval-percentage APPROVAL-THRESHOLD) ERR-INSUFFICIENT-APPROVAL)
            
            ;; Mark as approved and released
            (map-set milestones milestone-id
                (merge milestone-data {
                    is-approved: true,
                    is-released: true
                })
            )
            
            ;; Transfer funds to startup (simplified - would need proper escrow)
            (try! (as-contract (stx-transfer? 
                (get target-amount milestone-data) 
                tx-sender 
                (get startup-principal milestone-data))))
            
            ;; Update startup milestone tracking
            (match (map-get? startup-milestones (get startup-principal milestone-data))
                existing-data (begin
                    (let (
                        (new-completed (+ (get completed-milestones existing-data) u1))
                        (new-active (- (get active-milestones existing-data) u1))
                        (new-total-received (+ (get total-received existing-data) (get target-amount milestone-data)))
                        (new-success-rate (/ (* new-completed u10000) (+ new-completed new-active)))
                    )
                        (map-set startup-milestones (get startup-principal milestone-data)
                            (merge existing-data {
                                active-milestones: new-active,
                                completed-milestones: new-completed,
                                total-received: new-total-received,
                                success-rate: new-success-rate,
                                last-milestone-time: current-time
                            })
                        )
                    )
                )
                false
            )
            
            ;; Update global counters
            (var-set total-funds-released (+ (var-get total-funds-released) (get target-amount milestone-data)))
            
            (ok (get target-amount milestone-data))
        )
    )
)

;; Setup investor voting power based on their stake
(define-public (setup-voting-power 
    (round-id uint)
    (investor principal)
    (stake-amount uint)
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (> stake-amount u0) ERR-INVALID-AMOUNT)
        
        (let (
            (voting-power (/ stake-amount u1000)) ;; 1 voting power per 1000 microSTX
        )
            (map-set investor-voting-power { round-id: round-id, investor: investor } {
                stake-amount: stake-amount,
                voting-power: voting-power,
                total-votes-cast: u0,
                participation-rate: u0
            })
        )
        
        (ok true)
    )
)

;; Distribute equity tokens to investors
(define-public (distribute-equity 
    (round-id uint)
    (investor principal)
    (equity-amount uint)
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (> equity-amount u0) ERR-INVALID-AMOUNT)
        
        (let (
            (current-time u1000)
        )
            (match (map-get? equity-distributions { round-id: round-id, investor: investor })
                existing-equity (map-set equity-distributions { round-id: round-id, investor: investor }
                    (merge existing-equity {
                        total-equity: (+ (get total-equity existing-equity) equity-amount),
                        pending-equity: (+ (get pending-equity existing-equity) equity-amount),
                        last-distribution: current-time
                    })
                )
                (map-set equity-distributions { round-id: round-id, investor: investor } {
                    total-equity: equity-amount,
                    released-equity: u0,
                    pending-equity: equity-amount,
                    last-distribution: current-time
                })
            )
        )
        
        (ok true)
    )
)

;; Update milestone metrics (community feedback)
(define-public (update-milestone-feedback 
    (milestone-id uint)
    (community-feedback uint)
    (risk-assessment uint)
)
    (let (
        (existing-metrics (unwrap! (map-get? milestone-metrics milestone-id) ERR-MILESTONE-NOT-FOUND))
        (current-time u1000)
    )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (and (<= community-feedback u100) (<= risk-assessment u100)) ERR-INVALID-AMOUNT)
        
        (map-set milestone-metrics milestone-id
            (merge existing-metrics {
                community-feedback: community-feedback,
                risk-assessment: risk-assessment,
                updated-time: current-time
            })
        )
        
        (ok true)
    )
)

;; Read-only functions

;; Get milestone details
(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones milestone-id)
)

;; Get milestone vote
(define-read-only (get-milestone-vote (milestone-id uint) (voter principal))
    (map-get? milestone-votes { milestone-id: milestone-id, voter: voter })
)

;; Get startup milestone summary
(define-read-only (get-startup-milestones (startup principal))
    (map-get? startup-milestones startup)
)

;; Get investor voting power
(define-read-only (get-voting-power (round-id uint) (investor principal))
    (map-get? investor-voting-power { round-id: round-id, investor: investor })
)

;; Get milestone metrics
(define-read-only (get-milestone-metrics (milestone-id uint))
    (map-get? milestone-metrics milestone-id)
)

;; Get equity distribution
(define-read-only (get-equity-distribution (round-id uint) (investor principal))
    (map-get? equity-distributions { round-id: round-id, investor: investor })
)

;; Get total milestones count
(define-read-only (get-total-milestones)
    (var-get total-milestones)
)

;; Get total funds released
(define-read-only (get-total-funds-released)
    (var-get total-funds-released)
)

;; Check if milestone voting is active
(define-read-only (is-voting-active (milestone-id uint))
    (match (map-get? milestones milestone-id)
        milestone-data (let (
            (current-time u1000)
        )
            (and 
                (get is-completed milestone-data)
                (> current-time (get voting-start milestone-data))
                (< current-time (get voting-end milestone-data))
            )
        )
        false
    )
)

;; Calculate milestone approval status
(define-read-only (get-milestone-approval-status (milestone-id uint))
    (match (map-get? milestones milestone-id)
        milestone-data (if (> (get total-votes milestone-data) u0)
            (let (
                (approval-percentage (/ (* (get approval-votes milestone-data) u10000) 
                                       (get total-votes milestone-data)))
            )
                (some {
                    approval-percentage: approval-percentage,
                    is-approved: (>= approval-percentage APPROVAL-THRESHOLD),
                    total-votes: (get total-votes milestone-data),
                    approval-votes: (get approval-votes milestone-data)
                })
            )
            none
        )
        none
    )
)

;; title: milestone-payment-system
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

