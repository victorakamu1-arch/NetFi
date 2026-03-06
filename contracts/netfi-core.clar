;; NetFi Core - Blockchain Internet Provider Smart Contract
;; Community-managed mesh network billing and governance system

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NODE-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-NODE-ALREADY-EXISTS (err u104))
(define-constant ERR-INVALID-LOCATION (err u105))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u106))
(define-constant ERR-ALREADY-VOTED (err u107))
(define-constant ERR-VOTING-PERIOD-ENDED (err u108))
(define-constant ERR-INVALID-BANDWIDTH (err u109))
(define-constant ERR-INVALID-RATE (err u110))

;; Token configuration
(define-constant TOTAL-SUPPLY u100000000000000) ;; 100M tokens with 6 decimals
(define-constant DECIMALS u6)
(define-constant MIN-BANDWIDTH u10) ;; Minimum 10 Mbps
(define-constant MAX-BANDWIDTH u10000) ;; Maximum 10 Gbps
(define-constant MIN-RATE u1) ;; Minimum rate per MB
(define-constant MAX-RATE u1000) ;; Maximum rate per MB
(define-constant VOTING-PERIOD u144) ;; 24 hours in blocks (10 min blocks)
(define-constant REPUTATION-THRESHOLD u1000) ;; Minimum reputation for governance

;; Data structures
(define-map token-balances principal uint)
(define-map node-registry principal {
  owner: principal,
  location: (string-ascii 64),
  bandwidth: uint,
  rate-per-mb: uint,
  reputation: uint,
  total-bandwidth-provided: uint,
  uptime-score: uint,
  is-active: bool,
  registered-at: uint
})

(define-map usage-records {
  user: principal,
  node: principal,
  period: uint
} {
  bandwidth-consumed: uint,
  amount-paid: uint,
  quality-score: uint
})

(define-map governance-proposals uint {
  proposer: principal,
  title: (string-ascii 128),
  description: (string-ascii 512),
  proposal-type: (string-ascii 32),
  parameter-name: (string-ascii 32),
  parameter-value: uint,
  votes-for: uint,
  votes-against: uint,
  voting-ends: uint,
  executed: bool,
  created-at: uint
})

(define-map votes {
  proposal-id: uint,
  voter: principal
} {
  vote: bool,
  voting-power: uint,
  voted-at: uint
})

(define-map network-parameters (string-ascii 32) uint)

;; Data variables
(define-data-var total-nodes uint u0)
(define-data-var total-proposals uint u0)
(define-data-var network-treasury uint u0)
(define-data-var current-block-height uint u0)

;; Initialize network parameters
(map-set network-parameters "base-rate" u50) ;; Base rate per MB
(map-set network-parameters "quality-bonus" u10) ;; Quality bonus percentage
(map-set network-parameters "reputation-bonus" u5) ;; Reputation bonus percentage
(map-set network-parameters "min-stake" u1000000) ;; Minimum stake to become node

;; Token functions
(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? token-balances account))
)

(define-read-only (get-total-supply)
  TOTAL-SUPPLY
)

(define-read-only (get-decimals)
  DECIMALS
)

(define-private (transfer-token (from principal) (to principal) (amount uint))
  (let (
    (from-balance (get-balance from))
    (to-balance (get-balance to))
  )
    (asserts! (>= from-balance amount) ERR-INSUFFICIENT-BALANCE)
    (map-set token-balances from (- from-balance amount))
    (map-set token-balances to (+ to-balance amount))
    (ok amount)
  )
)

;; Node management functions
(define-public (register-node (location (string-ascii 64)) (bandwidth uint) (rate-per-mb uint))
  (let (
    (node-id tx-sender)
    (min-stake (unwrap-panic (map-get? network-parameters "min-stake")))
    (current-balance (get-balance tx-sender))
  )
    ;; Validation checks
    (asserts! (is-none (map-get? node-registry node-id)) ERR-NODE-ALREADY-EXISTS)
    (asserts! (>= (len location) u5) ERR-INVALID-LOCATION)
    (asserts! (and (>= bandwidth MIN-BANDWIDTH) (<= bandwidth MAX-BANDWIDTH)) ERR-INVALID-BANDWIDTH)
    (asserts! (and (>= rate-per-mb MIN-RATE) (<= rate-per-mb MAX-RATE)) ERR-INVALID-RATE)
    (asserts! (>= current-balance min-stake) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer stake to treasury
    (try! (transfer-token tx-sender (as-contract tx-sender) min-stake))
    (var-set network-treasury (+ (var-get network-treasury) min-stake))
    
    ;; Register node
    (map-set node-registry node-id {
      owner: tx-sender,
      location: location,
      bandwidth: bandwidth,
      rate-per-mb: rate-per-mb,
      reputation: u100, ;; Starting reputation
      total-bandwidth-provided: u0,
      uptime-score: u100, ;; Starting uptime score
      is-active: true,
      registered-at: stacks-block-height
    })
    
    (var-set total-nodes (+ (var-get total-nodes) u1))
    (ok node-id)
  )
)

(define-public (update-node-status (node principal) (is-active bool))
  (let (
    (node-data (unwrap! (map-get? node-registry node) ERR-NODE-NOT-FOUND))
  )
    (asserts! (is-eq (get owner node-data) tx-sender) ERR-UNAUTHORIZED)
    (map-set node-registry node (merge node-data { is-active: is-active }))
    (ok is-active)
  )
)

(define-public (update-node-reputation (node principal) (reputation-change int))
  (let (
    (node-data (unwrap! (map-get? node-registry node) ERR-NODE-NOT-FOUND))
    (current-reputation (get reputation node-data))
    (new-reputation (if (> reputation-change 0)
                      (+ current-reputation (to-uint reputation-change))
                      (if (> current-reputation (to-uint (- reputation-change)))
                        (- current-reputation (to-uint (- reputation-change)))
                        u0)))
  )
    ;; Only contract owner or governance can update reputation
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set node-registry node (merge node-data { reputation: new-reputation }))
    (ok new-reputation)
  )
)

;; Bandwidth and billing functions
(define-public (purchase-credits (amount uint))
  (let (
    (user-balance (get-balance tx-sender))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= user-balance amount) ERR-INSUFFICIENT-BALANCE)
    ;; Credits are represented as token balance - no additional tracking needed
    (ok amount)
  )
)

(define-public (consume-bandwidth (node principal) (bandwidth-mb uint) (quality-score uint))
  (let (
    (node-data (unwrap! (map-get? node-registry node) ERR-NODE-NOT-FOUND))
    (user-balance (get-balance tx-sender))
    (base-cost (* bandwidth-mb (get rate-per-mb node-data)))
    (quality-bonus (/ (* base-cost (unwrap-panic (map-get? network-parameters "quality-bonus"))) u100))
    (reputation-bonus (/ (* base-cost (unwrap-panic (map-get? network-parameters "reputation-bonus"))) u100))
    (total-cost (+ base-cost quality-bonus reputation-bonus))
    (period (/ stacks-block-height u144)) ;; Daily billing period
  )
    (asserts! (get is-active node-data) ERR-NODE-NOT-FOUND)
    (asserts! (> bandwidth-mb u0) ERR-INVALID-AMOUNT)
    (asserts! (>= user-balance total-cost) ERR-INSUFFICIENT-BALANCE)
    (asserts! (<= quality-score u100) ERR-INVALID-AMOUNT)
    
    ;; Process payment
    (try! (transfer-token tx-sender node total-cost))
    
    ;; Record usage
    (map-set usage-records 
      { user: tx-sender, node: node, period: period }
      {
        bandwidth-consumed: bandwidth-mb,
        amount-paid: total-cost,
        quality-score: quality-score
      }
    )
    
    ;; Update node statistics
    (map-set node-registry node 
      (merge node-data {
        total-bandwidth-provided: (+ (get total-bandwidth-provided node-data) bandwidth-mb)
      })
    )
    
    (ok total-cost)
  )
)

;; Governance functions
(define-public (create-proposal (title (string-ascii 128)) 
                               (description (string-ascii 512))
                               (proposal-type (string-ascii 32))
                               (parameter-name (string-ascii 32))
                               (parameter-value uint))
  (let (
    (proposer-balance (get-balance tx-sender))
    (proposal-id (+ (var-get total-proposals) u1))
    (voting-ends (+ stacks-block-height VOTING-PERIOD))
  )
    (asserts! (>= proposer-balance REPUTATION-THRESHOLD) ERR-INSUFFICIENT-BALANCE)
    
    (map-set governance-proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      proposal-type: proposal-type,
      parameter-name: parameter-name,
      parameter-value: parameter-value,
      votes-for: u0,
      votes-against: u0,
      voting-ends: voting-ends,
      executed: false,
      created-at: stacks-block-height
    })
    
    (var-set total-proposals proposal-id)
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let (
    (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (voter-balance (get-balance tx-sender))
    (voting-power voter-balance)
    (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
  )
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (asserts! (<= stacks-block-height (get voting-ends proposal)) ERR-VOTING-PERIOD-ENDED)
    (asserts! (> voting-power u0) ERR-INSUFFICIENT-BALANCE)
    
    ;; Record vote
    (map-set votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote, voting-power: voting-power, voted-at: stacks-block-height }
    )
    
    ;; Update proposal vote counts
    (if vote
      (map-set governance-proposals proposal-id 
        (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
      )
      (map-set governance-proposals proposal-id 
        (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
      )
    )
    
    (ok voting-power)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
    (approval-threshold (/ (* TOTAL-SUPPLY u50) u100)) ;; 50% of total supply
  )
    (asserts! (not (get executed proposal)) ERR-UNAUTHORIZED)
    (asserts! (> stacks-block-height (get voting-ends proposal)) ERR-VOTING-PERIOD-ENDED)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR-UNAUTHORIZED)
    (asserts! (>= total-votes approval-threshold) ERR-INSUFFICIENT-BALANCE)
    
    ;; Execute proposal based on type
    (if (is-eq (get proposal-type proposal) "parameter")
      (map-set network-parameters 
        (get parameter-name proposal) 
        (get parameter-value proposal)
      )
      ;; Add more proposal types here as needed
      true
    )
    
    ;; Mark as executed
    (map-set governance-proposals proposal-id 
      (merge proposal { executed: true })
    )
    
    (ok true)
  )
)

;; Read-only functions for data retrieval
(define-read-only (get-node-info (node principal))
  (map-get? node-registry node)
)

(define-read-only (get-usage-record (user principal) (node principal) (period uint))
  (map-get? usage-records { user: user, node: node, period: period })
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? governance-proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-network-parameter (param-name (string-ascii 32)))
  (map-get? network-parameters param-name)
)

(define-read-only (get-network-stats)
  {
    total-nodes: (var-get total-nodes),
    total-proposals: (var-get total-proposals),
    network-treasury: (var-get network-treasury),
    total-supply: TOTAL-SUPPLY
  }
)

;; Initialize contract with initial token distribution
(map-set token-balances CONTRACT-OWNER TOTAL-SUPPLY)

;; title: netfi-core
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

