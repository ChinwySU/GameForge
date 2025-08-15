;; GameForge Decentralized Gaming Platform Smart Contract
;; A Stacks-based gaming ecosystem with NFT assets, player progression, and cross-game rewards

;; Constants
(define-constant platform-admin tx-sender)
(define-constant error-admin-only (err u100))
(define-constant error-not-found (err u101))
(define-constant error-already-exists (err u102))
(define-constant error-insufficient-supply (err u103))
(define-constant error-invalid-input (err u104))
(define-constant error-unauthorized (err u105))

;; Data Variables
(define-data-var next-title-id uint u1)
(define-data-var next-asset-id uint u1)
(define-data-var commission-rate uint u300) ;; 3% in basis points

;; Data Maps
(define-map game-titles 
    uint 
    {
        title: (string-ascii 50),
        creator: principal,
        is-active: bool,
        player-count: uint,
        launch-block: uint
    }
)

(define-map gamer-accounts 
    principal 
    {
        handle: (string-ascii 30),
        experience-points: uint,
        titles-played: uint,
        assets-collected: uint,
        badges-earned: uint,
        registration-block: uint
    }
)

(define-map digital-assets 
    uint 
    {
        title-id: uint,
        asset-name: (string-ascii 50),
        tier: (string-ascii 20),
        cost: uint,
        max-supply: uint,
        current-minted: uint,
        is-available: bool
    }
)

(define-map gamer-inventory 
    {gamer: principal, asset-id: uint} 
    {
        amount: uint,
        obtained-at: uint
    }
)

(define-map title-leaderboard 
    {gamer: principal, title-id: uint} 
    {
        best-score: uint,
        last-session: uint,
        play-count: uint
    }
)

(define-map reward-badges 
    uint 
    {
        badge-name: (string-ascii 50),
        badge-info: (string-ascii 100),
        stx-bonus: uint,
        is-active: bool
    }
)

(define-map gamer-badges 
    {gamer: principal, badge-id: uint} 
    bool
)

;; Public Functions

;; Register a new game title on the platform
(define-public (register-title (title (string-ascii 50)))
    (let 
        ((title-id (var-get next-title-id)))
        (asserts! (is-eq tx-sender platform-admin) error-admin-only)
        (map-set game-titles title-id {
            title: title,
            creator: tx-sender,
            is-active: true,
            player-count: u0,
            launch-block: stacks-block-height
        })
        (var-set next-title-id (+ title-id u1))
        (ok title-id)
    )
)

;; Create gamer account
(define-public (create-account (handle (string-ascii 30)))
    (let 
        ((existing-account (map-get? gamer-accounts tx-sender)))
        (asserts! (is-none existing-account) error-already-exists)
        (map-set gamer-accounts tx-sender {
            handle: handle,
            experience-points: u0,
            titles-played: u0,
            assets-collected: u0,
            badges-earned: u0,
            registration-block: stacks-block-height
        })
        (ok true)
    )
)

;; Record gameplay session and score
(define-public (record-session (title-id uint) (session-score uint))
    (let 
        ((game-title (unwrap! (map-get? game-titles title-id) error-not-found))
         (current-record (default-to 
            {best-score: u0, last-session: u0, play-count: u0} 
            (map-get? title-leaderboard {gamer: tx-sender, title-id: title-id})))
         (gamer-account (unwrap! (map-get? gamer-accounts tx-sender) error-not-found)))
        
        (asserts! (get is-active game-title) error-not-found)
        
        ;; Update leaderboard if new high score
        (if (> session-score (get best-score current-record))
            (begin
                (map-set title-leaderboard 
                    {gamer: tx-sender, title-id: title-id}
                    {
                        best-score: session-score,
                        last-session: stacks-block-height,
                        play-count: (+ (get play-count current-record) u1)
                    }
                )
                ;; Update gamer account stats
                (map-set gamer-accounts tx-sender
                    (merge gamer-account {
                        experience-points: (+ (get experience-points gamer-account) session-score),
                        titles-played: (if (is-eq (get play-count current-record) u0) 
                                        (+ (get titles-played gamer-account) u1)
                                        (get titles-played gamer-account))
                    })
                )
                (ok true)
            )
            (ok false)
        )
    )
)

;; Create digital asset (NFT)
(define-public (create-asset (title-id uint) (asset-name (string-ascii 50)) (tier (string-ascii 20)) (cost uint) (max-supply uint))
    (let 
        ((asset-id (var-get next-asset-id))
         (game-title (unwrap! (map-get? game-titles title-id) error-not-found)))
        
        (asserts! (is-eq tx-sender (get creator game-title)) error-unauthorized)
        (asserts! (> max-supply u0) error-invalid-input)
        
        (map-set digital-assets asset-id {
            title-id: title-id,
            asset-name: asset-name,
            tier: tier,
            cost: cost,
            max-supply: max-supply,
            current-minted: u0,
            is-available: true
        })
        (var-set next-asset-id (+ asset-id u1))
        (ok asset-id)
    )
)

;; Acquire digital asset
(define-public (acquire-asset (asset-id uint))
    (let 
        ((digital-asset (unwrap! (map-get? digital-assets asset-id) error-not-found))
         (existing-inventory (map-get? gamer-inventory {gamer: tx-sender, asset-id: asset-id}))
         (current-amount (match existing-inventory 
                            some-inventory (get amount some-inventory)
                            u0))
         (gamer-account (unwrap! (map-get? gamer-accounts tx-sender) error-not-found)))
        
        (asserts! (get is-available digital-asset) error-not-found)
        (asserts! (< (get current-minted digital-asset) (get max-supply digital-asset)) error-insufficient-supply)
        
        ;; Transfer STX for asset purchase
        (try! (stx-transfer? (get cost digital-asset) tx-sender platform-admin))
        
        ;; Update asset minted count
        (map-set digital-assets asset-id
            (merge digital-asset {current-minted: (+ (get current-minted digital-asset) u1)})
        )
        
        ;; Update gamer's inventory
        (map-set gamer-inventory 
            {gamer: tx-sender, asset-id: asset-id}
            {
                amount: (+ current-amount u1),
                obtained-at: stacks-block-height
            }
        )
        
        ;; Update gamer account stats
        (map-set gamer-accounts tx-sender
            (merge gamer-account {
                assets-collected: (if (is-eq current-amount u0) 
                                   (+ (get assets-collected gamer-account) u1)
                                   (get assets-collected gamer-account))
            })
        )
        
        (ok true)
    )
)

;; Grant reward badge
(define-public (grant-badge (gamer principal) (badge-id uint))
    (let 
        ((reward-badge (unwrap! (map-get? reward-badges badge-id) error-not-found))
         (already-granted (default-to false (map-get? gamer-badges {gamer: gamer, badge-id: badge-id})))
         (gamer-account (unwrap! (map-get? gamer-accounts gamer) error-not-found)))
        
        (asserts! (is-eq tx-sender platform-admin) error-admin-only)
        (asserts! (not already-granted) error-already-exists)
        (asserts! (get is-active reward-badge) error-not-found)
        
        ;; Mark badge as earned
        (map-set gamer-badges {gamer: gamer, badge-id: badge-id} true)
        
        ;; Update gamer account stats
        (map-set gamer-accounts gamer
            (merge gamer-account {badges-earned: (+ (get badges-earned gamer-account) u1)})
        )
        
        ;; Award STX bonus if applicable
        (if (> (get stx-bonus reward-badge) u0)
            (as-contract (stx-transfer? (get stx-bonus reward-badge) tx-sender gamer))
            (ok true)
        )
    )
)

;; Read-only functions

(define-read-only (get-title (title-id uint))
    (map-get? game-titles title-id)
)

(define-read-only (get-gamer-account (gamer principal))
    (map-get? gamer-accounts gamer)
)

(define-read-only (get-gamer-record (gamer principal) (title-id uint))
    (map-get? title-leaderboard {gamer: gamer, title-id: title-id})
)

(define-read-only (get-digital-asset (asset-id uint))
    (map-get? digital-assets asset-id)
)

(define-read-only (get-gamer-asset (gamer principal) (asset-id uint))
    (map-get? gamer-inventory {gamer: gamer, asset-id: asset-id})
)

(define-read-only (get-reward-badge (badge-id uint))
    (map-get? reward-badges badge-id)
)

(define-read-only (has-badge (gamer principal) (badge-id uint))
    (default-to false (map-get? gamer-badges {gamer: gamer, badge-id: badge-id}))
)

(define-read-only (get-next-title-id)
    (var-get next-title-id)
)

(define-read-only (get-next-asset-id)
    (var-get next-asset-id)
)