;; RoboDAO - Blockchain Robotics DAO
;; A decentralized autonomous organization for managing shared development rights in robotics projects
;; Enables collaborative development, governance, and ownership of robotics innovations

;; ===========================================
;; CONSTANTS
;; ===========================================

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INSUFFICIENT-TOKENS (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-PROJECT-COMPLETED (err u105))
(define-constant ERR-VOTING-ENDED (err u106))
(define-constant ERR-VOTING-ONGOING (err u107))
(define-constant ERR-ALREADY-VOTED (err u108))
(define-constant ERR-INVALID-PERCENTAGE (err u109))
(define-constant ERR-INSUFFICIENT-RIGHTS (err u110))

;; DAO configuration constants
(define-constant MIN-TOKENS-TO-PROPOSE u1000)
(define-constant VOTING-PERIOD u144) ;; ~24 hours in blocks
(define-constant MIN-QUORUM u50) ;; 50% participation required
(define-constant INITIAL-TOKENS u1000)
(define-constant MAX-PERCENTAGE u100)

;; ===========================================
;; DATA STRUCTURES
;; ===========================================

;; Member data structure
(define-map members 
    principal
    {
        tokens: uint,
        contributions: uint,
        projects-created: uint,
        total-rewards: uint,
        joined-at: uint
    }
)

;; Project data structure
(define-map projects
    uint
    {
        name: (string-ascii 64),
        description: (string-ascii 256),
        creator: principal,
        status: (string-ascii 20),
        total-funding: uint,
        completion-percentage: uint,
        created-at: uint,
        updated-at: uint,
        category: (string-ascii 32),
        required-skills: (string-ascii 128)
    }
)

;; Development rights mapping
(define-map dev-rights
    { project-id: uint, developer: principal }
    {
        percentage: uint,
        role: (string-ascii 32),
        assigned-at: uint,
        is-active: bool,
        contribution-score: uint
    }
)

;; Governance proposals
(define-map proposals
    uint
    {
        title: (string-ascii 64),
        description: (string-ascii 256),
        proposer: principal,
        proposal-type: (string-ascii 32),
        target-project: (optional uint),
        voting-start: uint,
        voting-end: uint,
        votes-for: uint,
        votes-against: uint,
        executed: bool,
        created-at: uint
    }
)

;; Vote tracking
(define-map votes
    { proposal-id: uint, voter: principal }
    {
        vote: bool,
        tokens-used: uint,
        voted-at: uint
    }
)

;; Project contributions
(define-map contributions
    { project-id: uint, contributor: principal }
    {
        amount: uint,
        contribution-type: (string-ascii 32),
        timestamp: uint,
        verified: bool,
        reward-claimed: bool
    }
)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

(define-data-var next-project-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var dao-treasury uint u0)
(define-data-var total-members uint u0)
(define-data-var total-projects uint u0)
(define-data-var contract-owner principal tx-sender)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Check if user is a DAO member
(define-private (is-member (user principal))
    (is-some (map-get? members user))
)

;; Get member tokens safely
(define-private (get-member-tokens (member principal))
    (match (map-get? members member)
        member-data (get tokens member-data)
        u0
    )
)

;; Calculate voting power based on tokens and contributions
(define-private (calculate-voting-power (member principal))
    (let (
        (tokens (get-member-tokens member))
        (member-contributions (match (map-get? members member)
            member-data (get contributions member-data)
            u0
        ))
    )
        (+ tokens (/ member-contributions u10))
    )
)

;; Validate percentage (0-100)
(define-private (is-valid-percentage (percentage uint))
    (<= percentage MAX-PERCENTAGE)
)

;; Calculate reward based on contribution and project success
(define-private (calculate-reward (project-id uint) (contributor principal))
    (let (
        (project (unwrap! (map-get? projects project-id) u0))
        (completion (get completion-percentage project))
        (funding (get total-funding project))
        (contrib-data (map-get? contributions { project-id: project-id, contributor: contributor }))
    )
        (match contrib-data
            data (/ (* (get amount data) completion funding) u10000)
            u0
        )
    )
)

;; Check if proposal voting period is active
(define-private (is-voting-active (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal 
            (and 
                (>= stacks-block-height (get voting-start proposal))
                (<= stacks-block-height (get voting-end proposal))
            )
        false
    )
)

;; ===========================================
;; PUBLIC FUNCTIONS - MEMBERSHIP
;; ===========================================

;; Join the DAO as a new member
(define-public (join-dao)
    (let (
        (caller tx-sender)
    )
        (asserts! (not (is-member caller)) ERR-ALREADY-EXISTS)
        (map-set members caller {
            tokens: INITIAL-TOKENS,
            contributions: u0,
            projects-created: u0,
            total-rewards: u0,
            joined-at: stacks-block-height
        })
        (var-set total-members (+ (var-get total-members) u1))
        (ok true)
    )
)

;; Get member information
(define-read-only (get-member-info (member principal))
    (map-get? members member)
)

;; ===========================================
;; PUBLIC FUNCTIONS - PROJECT MANAGEMENT
;; ===========================================

;; Create a new robotics project
(define-public (create-project 
    (name (string-ascii 64))
    (description (string-ascii 256))
    (category (string-ascii 32))
    (required-skills (string-ascii 128))
    (initial-funding uint)
)
    (let (
        (caller tx-sender)
        (project-id (var-get next-project-id))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (> initial-funding u0) ERR-INVALID-AMOUNT)
        
        ;; Create the project
        (map-set projects project-id {
            name: name,
            description: description,
            creator: caller,
            status: "active",
            total-funding: initial-funding,
            completion-percentage: u0,
            created-at: stacks-block-height,
            updated-at: stacks-block-height,
            category: category,
            required-skills: required-skills
        })
        
        ;; Assign full development rights to creator
        (map-set dev-rights { project-id: project-id, developer: caller } {
            percentage: u100,
            role: "lead-developer",
            assigned-at: stacks-block-height,
            is-active: true,
            contribution-score: u0
        })
        
        ;; Update member stats
        (map-set members caller 
            (merge 
                (unwrap! (map-get? members caller) ERR-NOT-FOUND)
                { projects-created: (+ 
                    (get projects-created (unwrap! (map-get? members caller) ERR-NOT-FOUND)) 
                    u1
                )}
            )
        )
        
        ;; Update counters
        (var-set next-project-id (+ project-id u1))
        (var-set total-projects (+ (var-get total-projects) u1))
        (var-set dao-treasury (+ (var-get dao-treasury) initial-funding))
        
        (ok project-id)
    )
)

;; Get project information
(define-read-only (get-project-info (project-id uint))
    (map-get? projects project-id)
)

;; Update project status and completion
(define-public (update-project (project-id uint) (completion-percentage uint) (status (string-ascii 20)))
    (let (
        (caller tx-sender)
        (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq caller (get creator project)) ERR-NOT-AUTHORIZED)
        (asserts! (is-valid-percentage completion-percentage) ERR-INVALID-PERCENTAGE)
        
        (map-set projects project-id 
            (merge project {
                completion-percentage: completion-percentage,
                status: status,
                updated-at: stacks-block-height
            })
        )
        (ok true)
    )
)

;; ===========================================
;; PUBLIC FUNCTIONS - DEVELOPMENT RIGHTS
;; ===========================================

;; Assign development rights to a developer
(define-public (assign-dev-rights 
    (project-id uint)
    (developer principal)
    (percentage uint)
    (role (string-ascii 32))
)
    (let (
        (caller tx-sender)
        (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (is-member developer) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq caller (get creator project)) ERR-NOT-AUTHORIZED)
        (asserts! (is-valid-percentage percentage) ERR-INVALID-PERCENTAGE)
        
        (map-set dev-rights { project-id: project-id, developer: developer } {
            percentage: percentage,
            role: role,
            assigned-at: stacks-block-height,
            is-active: true,
            contribution-score: u0
        })
        (ok true)
    )
)

;; Get development rights for a project and developer
(define-read-only (get-dev-rights (project-id uint) (developer principal))
    (map-get? dev-rights { project-id: project-id, developer: developer })
)

;; ===========================================
;; PUBLIC FUNCTIONS - CONTRIBUTIONS
;; ===========================================

;; Record a contribution to a project
(define-public (contribute-to-project 
    (project-id uint)
    (amount uint)
    (contribution-type (string-ascii 32))
)
    (let (
        (caller tx-sender)
        (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (not (is-eq (get status project) "completed")) ERR-PROJECT-COMPLETED)
        
        ;; Record the contribution
        (map-set contributions { project-id: project-id, contributor: caller } {
            amount: amount,
            contribution-type: contribution-type,
            timestamp: stacks-block-height,
            verified: false,
            reward-claimed: false
        })
        
        ;; Update member contributions
        (map-set members caller 
            (merge 
                (unwrap! (map-get? members caller) ERR-NOT-FOUND)
                { contributions: (+ 
                    (get contributions (unwrap! (map-get? members caller) ERR-NOT-FOUND)) 
                    amount
                )}
            )
        )
        
        (ok true)
    )
)

;; ===========================================
;; PUBLIC FUNCTIONS - GOVERNANCE
;; ===========================================

;; Submit a governance proposal
(define-public (submit-proposal 
    (title (string-ascii 64))
    (description (string-ascii 256))
    (proposal-type (string-ascii 32))
    (target-project (optional uint))
)
    (let (
        (caller tx-sender)
        (proposal-id (var-get next-proposal-id))
        (member-tokens (get-member-tokens caller))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (>= member-tokens MIN-TOKENS-TO-PROPOSE) ERR-INSUFFICIENT-TOKENS)
        
        (map-set proposals proposal-id {
            title: title,
            description: description,
            proposer: caller,
            proposal-type: proposal-type,
            target-project: target-project,
            voting-start: (+ stacks-block-height u1),
            voting-end: (+ stacks-block-height VOTING-PERIOD),
            votes-for: u0,
            votes-against: u0,
            executed: false,
            created-at: stacks-block-height
        })
        
        (var-set next-proposal-id (+ proposal-id u1))
        (ok proposal-id)
    )
)

;; Vote on a governance proposal
(define-public (vote-on-proposal (proposal-id uint) (support bool))
    (let (
        (caller tx-sender)
        (voting-power (calculate-voting-power caller))
        (proposal (unwrap! (map-get? proposals proposal-id) ERR-NOT-FOUND))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (is-voting-active proposal-id) ERR-VOTING-ENDED)
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) ERR-ALREADY-VOTED)
        (asserts! (> voting-power u0) ERR-INSUFFICIENT-TOKENS)
        
        ;; Record the vote
        (map-set votes { proposal-id: proposal-id, voter: caller } {
            vote: support,
            tokens-used: voting-power,
            voted-at: stacks-block-height
        })
        
        ;; Update proposal vote counts
        (if support
            (map-set proposals proposal-id 
                (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
            )
            (map-set proposals proposal-id 
                (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
            )
        )
        
        (ok true)
    )
)

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
    (map-get? proposals proposal-id)
)

;; ===========================================
;; PUBLIC FUNCTIONS - REWARDS
;; ===========================================

;; Claim rewards for project contributions
(define-public (claim-rewards (project-id uint))
    (let (
        (caller tx-sender)
        (reward-amount (calculate-reward project-id caller))
        (contrib-key { project-id: project-id, contributor: caller })
        (contribution (unwrap! (map-get? contributions contrib-key) ERR-NOT-FOUND))
    )
        (asserts! (is-member caller) ERR-NOT-AUTHORIZED)
        (asserts! (> reward-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (get verified contribution) ERR-NOT-AUTHORIZED)
        (asserts! (not (get reward-claimed contribution)) ERR-ALREADY-EXISTS)
        
        ;; Mark reward as claimed
        (map-set contributions contrib-key 
            (merge contribution { reward-claimed: true })
        )
        
        ;; Update member total rewards
        (map-set members caller 
            (merge 
                (unwrap! (map-get? members caller) ERR-NOT-FOUND)
                { total-rewards: (+ 
                    (get total-rewards (unwrap! (map-get? members caller) ERR-NOT-FOUND)) 
                    reward-amount
                )}
            )
        )
        
        ;; Add tokens to member balance
        (map-set members caller 
            (merge 
                (unwrap! (map-get? members caller) ERR-NOT-FOUND)
                { tokens: (+ 
                    (get tokens (unwrap! (map-get? members caller) ERR-NOT-FOUND)) 
                    reward-amount
                )}
            )
        )
        
        (ok reward-amount)
    )
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get DAO statistics
(define-read-only (get-dao-stats)
    {
        total-members: (var-get total-members),
        total-projects: (var-get total-projects),
        treasury-balance: (var-get dao-treasury),
        next-project-id: (var-get next-project-id),
        next-proposal-id: (var-get next-proposal-id)
    }
)

;; Check if user has voted on a proposal
(define-read-only (has-voted (proposal-id uint) (voter principal))
    (is-some (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

;; Get contribution information
(define-read-only (get-contribution-info (project-id uint) (contributor principal))
    (map-get? contributions { project-id: project-id, contributor: contributor })
)

