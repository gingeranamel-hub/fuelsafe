;; Subsidy Token - Fuel Subsidy Tokenization Contract
;; A fungible token representing fuel subsidies that can be distributed to consumers
;; and redeemed at authorized fuel stations

;; SIP-010 compatible Fungible Token Implementation

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-AMOUNT (err u400))
(define-constant ERR-INSUFFICIENT-BALANCE (err u403))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-TOKEN-NOT-REDEEMABLE (err u410))
(define-constant ERR-STATION-NOT-AUTHORIZED (err u411))

;; Token metadata
(define-constant TOKEN-NAME "Fuel Subsidy Token")
(define-constant TOKEN-SYMBOL "FST")
(define-constant TOKEN-DECIMALS u6)
(define-constant TOKEN-URI (some u"https://fuelsafe.io/token-metadata"))

;; Data Variables
(define-data-var token-supply uint u0)
(define-data-var total-minted uint u0)
(define-data-var total-redeemed uint u0)
(define-data-var redemption-active bool true)

;; Data Maps

;; Token balances
(define-map balances
  principal
  uint
)

;; Government agencies authorized to mint tokens
(define-map authorized-minters
  principal
  {
    is-authorized: bool,
    agency-name: (string-ascii 100),
    authorized-by: principal,
    authorization-date: uint
  }
)

;; Authorized fuel stations
(define-map authorized-stations
  principal
  {
    is-authorized: bool,
    station-name: (string-ascii 100),
    location: (string-ascii 200),
    owner: principal,
    authorization-date: uint,
    total-redeemed: uint
  }
)

;; Consumer profiles
(define-map consumer-profiles
  principal
  {
    total-received: uint,
    total-redeemed: uint,
    last-distribution: uint,
    is-eligible: bool,
    profile-type: (string-ascii 50)
  }
)

;; Redemption records
(define-map redemption-records
  { consumer: principal, station: principal, redemption-id: uint }
  {
    amount: uint,
    timestamp: uint,
    fuel-type: (string-ascii 20),
    fuel-quantity: uint,
    transaction-hash: (buff 32)
  }
)

;; Token allocation programs
(define-map allocation-programs
  uint
  {
    program-name: (string-ascii 100),
    program-type: (string-ascii 50),
    total-allocated: uint,
    total-distributed: uint,
    start-date: uint,
    end-date: uint,
    eligibility-criteria: (string-ascii 200),
    created-by: principal,
    is-active: bool
  }
)

;; Redemption counter for unique IDs
(define-data-var redemption-counter uint u0)
(define-data-var program-counter uint u0)

;; Public Functions

;; SIP-010 Functions

;; Transfer tokens between users
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (or (is-eq tx-sender sender) (is-eq contract-caller sender)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (let ((sender-balance (get-balance sender)))
      (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
      (try! (ft-transfer? subsidy-token amount sender recipient))
      (print {action: "transfer", sender: sender, recipient: recipient, amount: amount, memo: memo})
      (ok true)
    )
  )
)

;; Get token name
(define-read-only (get-name)
  (ok TOKEN-NAME)
)

;; Get token symbol
(define-read-only (get-symbol)
  (ok TOKEN-SYMBOL)
)

;; Get token decimals
(define-read-only (get-decimals)
  (ok TOKEN-DECIMALS)
)

;; Get balance of a principal
(define-read-only (get-balance (who principal))
  (ft-get-balance subsidy-token who)
)

;; Get total supply
(define-read-only (get-total-supply)
  (ok (ft-get-supply subsidy-token))
)

;; Get token URI
(define-read-only (get-token-uri)
  (ok TOKEN-URI)
)

;; Custom Functions

;; Authorize government agency to mint tokens
(define-public (authorize-minter (minter principal) (agency-name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? authorized-minters minter)) ERR-ALREADY-EXISTS)
    (map-set authorized-minters minter {
      is-authorized: true,
      agency-name: agency-name,
      authorized-by: tx-sender,
      authorization-date: stacks-block-height
    })
    (print {action: "minter-authorized", minter: minter, agency: agency-name})
    (ok true)
  )
)

;; Revoke minting authorization
(define-public (revoke-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set authorized-minters minter {
      is-authorized: false,
      agency-name: (get agency-name (default-to {is-authorized: false, agency-name: "", authorized-by: tx-sender, authorization-date: u0} (map-get? authorized-minters minter))),
      authorized-by: tx-sender,
      authorization-date: stacks-block-height
    })
    (print {action: "minter-revoked", minter: minter})
    (ok true)
  )
)

;; Mint tokens (only authorized government agencies)
(define-public (mint (amount uint) (recipient principal))
  (let
    (
      (minter-info (map-get? authorized-minters tx-sender))
    )
    (asserts! (is-some minter-info) ERR-UNAUTHORIZED)
    (asserts! (get is-authorized (unwrap! minter-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (try! (ft-mint? subsidy-token amount recipient))
    (var-set total-minted (+ (var-get total-minted) amount))
    
    ;; Update consumer profile
    (let ((profile (default-to 
      {total-received: u0, total-redeemed: u0, last-distribution: u0, is-eligible: true, profile-type: "standard"}
      (map-get? consumer-profiles recipient))))
      (map-set consumer-profiles recipient (merge profile {
        total-received: (+ (get total-received profile) amount),
        last-distribution: stacks-block-height
      }))
    )
    
    (print {action: "mint", amount: amount, recipient: recipient, minter: tx-sender})
    (ok true)
  )
)

;; Authorize fuel station
(define-public (authorize-station (station principal) (station-name (string-ascii 100)) (location (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? authorized-stations station)) ERR-ALREADY-EXISTS)
    (map-set authorized-stations station {
      is-authorized: true,
      station-name: station-name,
      location: location,
      owner: station,
      authorization-date: stacks-block-height,
      total-redeemed: u0
    })
    (print {action: "station-authorized", station: station, name: station-name, location: location})
    (ok true)
  )
)

;; Redeem tokens at fuel station
(define-public (redeem-tokens (amount uint) (fuel-type (string-ascii 20)) (fuel-quantity uint))
  (let
    (
      (consumer tx-sender)
      (station contract-caller)
      (station-info (map-get? authorized-stations station))
      (consumer-balance (get-balance consumer))
      (redemption-id (+ (var-get redemption-counter) u1))
    )
    (asserts! (var-get redemption-active) ERR-TOKEN-NOT-REDEEMABLE)
    (asserts! (is-some station-info) ERR-STATION-NOT-AUTHORIZED)
    (asserts! (get is-authorized (unwrap! station-info ERR-STATION-NOT-AUTHORIZED)) ERR-STATION-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= consumer-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Burn the redeemed tokens
    (try! (ft-burn? subsidy-token amount consumer))
    
    ;; Update redemption counter and total redeemed
    (var-set redemption-counter redemption-id)
    (var-set total-redeemed (+ (var-get total-redeemed) amount))
    
    ;; Record redemption
    (map-set redemption-records { consumer: consumer, station: station, redemption-id: redemption-id } {
      amount: amount,
      timestamp: stacks-block-height,
      fuel-type: fuel-type,
      fuel-quantity: fuel-quantity,
      transaction-hash: 0x0000000000000000000000000000000000000000000000000000000000000000
    })
    
    ;; Update consumer profile
    (let ((profile (default-to 
      {total-received: u0, total-redeemed: u0, last-distribution: u0, is-eligible: true, profile-type: "standard"}
      (map-get? consumer-profiles consumer))))
      (map-set consumer-profiles consumer (merge profile {
        total-redeemed: (+ (get total-redeemed profile) amount)
      }))
    )
    
    ;; Update station stats
    (map-set authorized-stations station (merge (unwrap! station-info ERR-NOT-FOUND) {
      total-redeemed: (+ (get total-redeemed (unwrap! station-info ERR-NOT-FOUND)) amount)
    }))
    
    (print {action: "redeem", consumer: consumer, station: station, amount: amount, fuel-type: fuel-type, fuel-quantity: fuel-quantity, redemption-id: redemption-id})
    (ok redemption-id)
  )
)

;; Create allocation program
(define-public (create-allocation-program 
    (program-name (string-ascii 100))
    (program-type (string-ascii 50))
    (total-allocated uint)
    (duration uint)
    (eligibility-criteria (string-ascii 200))
  )
  (let
    (
      (program-id (+ (var-get program-counter) u1))
      (minter-info (map-get? authorized-minters tx-sender))
    )
    (asserts! (is-some minter-info) ERR-UNAUTHORIZED)
    (asserts! (get is-authorized (unwrap! minter-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> total-allocated u0) ERR-INVALID-AMOUNT)
    
    (map-set allocation-programs program-id {
      program-name: program-name,
      program-type: program-type,
      total-allocated: total-allocated,
      total-distributed: u0,
      start-date: stacks-block-height,
      end-date: (+ stacks-block-height duration),
      eligibility-criteria: eligibility-criteria,
      created-by: tx-sender,
      is-active: true
    })
    
    (var-set program-counter program-id)
    (print {action: "program-created", program-id: program-id, name: program-name, allocated: total-allocated})
    (ok program-id)
  )
)

;; Toggle redemption status
(define-public (toggle-redemption (active bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set redemption-active active)
    (print {action: "redemption-toggled", active: active})
    (ok active)
  )
)

;; Read-only Functions

;; Get minter authorization status
(define-read-only (get-minter-info (minter principal))
  (map-get? authorized-minters minter)
)

;; Get station authorization status
(define-read-only (get-station-info (station principal))
  (map-get? authorized-stations station)
)

;; Get consumer profile
(define-read-only (get-consumer-profile (consumer principal))
  (map-get? consumer-profiles consumer)
)

;; Get redemption record
(define-read-only (get-redemption-record (consumer principal) (station principal) (redemption-id uint))
  (map-get? redemption-records { consumer: consumer, station: station, redemption-id: redemption-id })
)

;; Get allocation program
(define-read-only (get-allocation-program (program-id uint))
  (map-get? allocation-programs program-id)
)

;; Get token statistics
(define-read-only (get-token-stats)
  {
    total-supply: (ft-get-supply subsidy-token),
    total-minted: (var-get total-minted),
    total-redeemed: (var-get total-redeemed),
    redemption-active: (var-get redemption-active),
    total-programs: (var-get program-counter)
  }
)

;; Check if redemption is active
(define-read-only (is-redemption-active)
  (var-get redemption-active)
)

;; Define the fungible token
(define-fungible-token subsidy-token)
