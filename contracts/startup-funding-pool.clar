;; Startup Funding Pool Contract
;; A decentralized venture funding platform enabling retail investors
;; to participate in startup funding with transparent due diligence

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-ROUND-NOT-FOUND (err u102))
(define-constant ERR-ROUND-CLOSED (err u103))
(define-constant ERR-ROUND-NOT-CLOSED (err u104))
(define-constant ERR-INSUFFICIENT-FUNDS (err u105))
(define-constant ERR-ALREADY-INVESTED (err u106))
(define-constant ERR-DUE-DILIGENCE-INCOMPLETE (err u107))
(define-constant ERR-MINIMUM-NOT-MET (err u108))
(define-constant MIN-INVESTMENT u1000000) ;; 1 STX minimum
(define-constant MAX-INVESTORS u100)

;; Data Variables
(define-data-var next-round-id uint u1)
(define-data-var total-rounds uint u0)
(define-data-var platform-fee uint u250) ;; 2.5% platform fee

;; Data Maps
(define-map funding-rounds uint {
    startup-principal: principal,
    target-amount: uint,
    raised-amount: uint,
    minimum-investment: uint,
    maximum-investment: uint,
    deadline: uint,
    is-active: bool,
    is-verified: bool,
    due-diligence-complete: bool,
    investor-count: uint,
    description: (string-ascii 500)
})

(define-map round-investments { round-id: uint, investor: principal } {
    amount: uint,
    investment-time: uint,
    equity-percentage: uint
})

(define-map startup-profiles principal {
    name: (string-ascii 100),
    description: (string-ascii 1000),
    website: (string-ascii 200),
    kyc-verified: bool,
    verification-time: uint,
    total-raised: uint,
    active-rounds: uint
})

(define-map investor-profiles principal {
    total-invested: uint,
    active-investments: uint,
    kyc-verified: bool,
    accredited-status: bool,
    first-investment: uint
})

(define-map due-diligence-reports uint {
    financial-score: uint,
    market-score: uint,
    team-score: uint,
    product-score: uint,
    overall-score: uint,
    verified-by: principal,
    verification-time: uint,
    report-hash: (buff 32)
})

;; Public Functions

;; Create a new funding round
(define-public (create-funding-round 
    (target-amount uint)
    (min-investment uint)
    (max-investment uint)
    (deadline uint)
    (description (string-ascii 500))
)
    (let (
        (round-id (var-get next-round-id))
        (current-time u1000)
    )
        (asserts! (> target-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (>= min-investment MIN-INVESTMENT) ERR-INVALID-AMOUNT)
        (asserts! (> max-investment min-investment) ERR-INVALID-AMOUNT)
        (asserts! (> deadline current-time) ERR-INVALID-AMOUNT)
        
        ;; Store the funding round
        (map-set funding-rounds round-id {
            startup-principal: tx-sender,
            target-amount: target-amount,
            raised-amount: u0,
            minimum-investment: min-investment,
            maximum-investment: max-investment,
            deadline: deadline,
            is-active: true,
            is-verified: false,
            due-diligence-complete: false,
            investor-count: u0,
            description: description
        })
        
        ;; Update startup profile
        (match (map-get? startup-profiles tx-sender)
            existing-profile (map-set startup-profiles tx-sender
                (merge existing-profile {
                    active-rounds: (+ (get active-rounds existing-profile) u1)
                })
            )
            (map-set startup-profiles tx-sender {
                name: "",
                description: "",
                website: "",
                kyc-verified: false,
                verification-time: u0,
                total-raised: u0,
                active-rounds: u1
            })
        )
        
        ;; Update counters
        (var-set next-round-id (+ round-id u1))
        (var-set total-rounds (+ (var-get total-rounds) u1))
        
        (ok round-id)
    )
)

;; Contribute to a funding round
(define-public (contribute-to-round (round-id uint) (amount uint))
    (let (
        (round-data (unwrap! (map-get? funding-rounds round-id) ERR-ROUND-NOT-FOUND))
        (current-time u1000)
        (investment-key { round-id: round-id, investor: tx-sender })
    )
        ;; Validation checks
        (asserts! (get is-active round-data) ERR-ROUND-CLOSED)
        (asserts! (< current-time (get deadline round-data)) ERR-ROUND-CLOSED)
        (asserts! (>= amount (get minimum-investment round-data)) ERR-INVALID-AMOUNT)
        (asserts! (<= amount (get maximum-investment round-data)) ERR-INVALID-AMOUNT)
        (asserts! (is-none (map-get? round-investments investment-key)) ERR-ALREADY-INVESTED)
        (asserts! (< (get investor-count round-data) MAX-INVESTORS) ERR-INVALID-AMOUNT)
        
        ;; Transfer STX from investor to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Calculate equity percentage (simplified)
        (let (
            (equity-pct (/ (* amount u10000) (get target-amount round-data)))
        )
            ;; Record the investment
            (map-set round-investments investment-key {
                amount: amount,
                investment-time: current-time,
                equity-percentage: equity-pct
            })
            
            ;; Update funding round data
            (map-set funding-rounds round-id
                (merge round-data {
                    raised-amount: (+ (get raised-amount round-data) amount),
                    investor-count: (+ (get investor-count round-data) u1)
                })
            )
            
            ;; Update investor profile
            (match (map-get? investor-profiles tx-sender)
                existing-profile (map-set investor-profiles tx-sender
                    (merge existing-profile {
                        total-invested: (+ (get total-invested existing-profile) amount),
                        active-investments: (+ (get active-investments existing-profile) u1)
                    })
                )
                (map-set investor-profiles tx-sender {
                    total-invested: amount,
                    active-investments: u1,
                    kyc-verified: false,
                    accredited-status: false,
                    first-investment: current-time
                })
            )
            
            (ok true)
        )
    )
)

;; Complete due diligence for a funding round
(define-public (complete-due-diligence 
    (round-id uint)
    (financial-score uint)
    (market-score uint)
    (team-score uint)
    (product-score uint)
    (report-hash (buff 32))
)
    (let (
        (round-data (unwrap! (map-get? funding-rounds round-id) ERR-ROUND-NOT-FOUND))
        (overall-score (/ (+ financial-score market-score team-score product-score) u4))
        (current-time u1000)
    )
        ;; Only contract owner can complete due diligence
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (and (<= financial-score u100) (<= market-score u100) 
                      (<= team-score u100) (<= product-score u100)) ERR-INVALID-AMOUNT)
        
        ;; Store due diligence report
        (map-set due-diligence-reports round-id {
            financial-score: financial-score,
            market-score: market-score,
            team-score: team-score,
            product-score: product-score,
            overall-score: overall-score,
            verified-by: tx-sender,
            verification-time: current-time,
            report-hash: report-hash
        })
        
        ;; Update round status
        (map-set funding-rounds round-id
            (merge round-data {
                due-diligence-complete: true,
                is-verified: (>= overall-score u70) ;; 70% minimum score
            })
        )
        
        (ok overall-score)
    )
)

;; Close funding round and distribute funds
(define-public (close-funding-round (round-id uint))
    (let (
        (round-data (unwrap! (map-get? funding-rounds round-id) ERR-ROUND-NOT-FOUND))
        (current-time u1000)
        (platform-fee-amount (/ (* (get raised-amount round-data) (var-get platform-fee)) u10000))
        (startup-amount (- (get raised-amount round-data) platform-fee-amount))
    )
        ;; Only startup or contract owner can close
        (asserts! (or (is-eq tx-sender (get startup-principal round-data))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
        (asserts! (get is-active round-data) ERR-ROUND-CLOSED)
        (asserts! (or (>= current-time (get deadline round-data))
                     (>= (get raised-amount round-data) (get target-amount round-data))) ERR-ROUND-NOT-CLOSED)
        
        ;; Check if minimum funding threshold met (50% of target)
        (let (
            (minimum-threshold (/ (get target-amount round-data) u2))
        )
            (if (>= (get raised-amount round-data) minimum-threshold)
                (begin
                    ;; Successful funding - transfer to startup
                    (try! (as-contract (stx-transfer? startup-amount tx-sender (get startup-principal round-data))))
                    (try! (as-contract (stx-transfer? platform-fee-amount tx-sender CONTRACT-OWNER)))
                    
                    ;; Update startup profile
                    (match (map-get? startup-profiles (get startup-principal round-data))
                        existing-profile (map-set startup-profiles (get startup-principal round-data)
                            (merge existing-profile {
                                total-raised: (+ (get total-raised existing-profile) (get raised-amount round-data)),
                                active-rounds: (- (get active-rounds existing-profile) u1)
                            })
                        )
                        false
                    )
                )
                ;; Failed funding - refund investors (would need additional function)
                false
            )
        )
        
        ;; Mark round as closed
        (map-set funding-rounds round-id
            (merge round-data {
                is-active: false
            })
        )
        
        (ok true)
    )
)

;; Update startup profile
(define-public (update-startup-profile 
    (name (string-ascii 100))
    (description (string-ascii 1000))
    (website (string-ascii 200))
)
    (match (map-get? startup-profiles tx-sender)
        existing-profile (begin
            (map-set startup-profiles tx-sender
                (merge existing-profile {
                    name: name,
                    description: description,
                    website: website
                })
            )
            (ok true)
        )
        ERR-NOT-AUTHORIZED
    )
)

;; Verify KYC for startup
(define-public (verify-startup-kyc (startup principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (match (map-get? startup-profiles startup)
            existing-profile (begin
                (map-set startup-profiles startup
                    (merge existing-profile {
                        kyc-verified: true,
                        verification-time: u1000
                    })
                )
                (ok true)
            )
            ERR-NOT-AUTHORIZED
        )
    )
)

;; Read-only functions

;; Get funding round details
(define-read-only (get-funding-round (round-id uint))
    (map-get? funding-rounds round-id)
)

;; Get investment details
(define-read-only (get-investment (round-id uint) (investor principal))
    (map-get? round-investments { round-id: round-id, investor: investor })
)

;; Get startup profile
(define-read-only (get-startup-profile (startup principal))
    (map-get? startup-profiles startup)
)

;; Get investor profile
(define-read-only (get-investor-profile (investor principal))
    (map-get? investor-profiles investor)
)

;; Get due diligence report
(define-read-only (get-due-diligence-report (round-id uint))
    (map-get? due-diligence-reports round-id)
)

;; Get total rounds count
(define-read-only (get-total-rounds)
    (var-get total-rounds)
)

;; Get platform fee
(define-read-only (get-platform-fee)
    (var-get platform-fee)
)

;; Check if round is active and accepting investments
(define-read-only (is-round-active (round-id uint))
    (match (map-get? funding-rounds round-id)
        round-data (and 
            (get is-active round-data)
            (< u1000 (get deadline round-data))
        )
        false
    )
)

;; title: startup-funding-pool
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

