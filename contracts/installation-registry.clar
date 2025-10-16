;; SolarNFT Installation Registry Contract
;; Manages solar installation properties, registrations, and verifications

;; Constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_PARAMS (err u103))
(define-constant ERR_ALREADY_VERIFIED (err u104))
(define-constant ERR_INSUFFICIENT_VERIFICATION (err u105))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Installation status constants
(define-constant STATUS_REGISTERED u1)
(define-constant STATUS_INSPECTOR_VERIFIED u2)
(define-constant STATUS_UTILITY_VERIFIED u3)
(define-constant STATUS_FULLY_VERIFIED u4)

;; Data Variables
(define-data-var next-installation-id uint u1)
(define-data-var total-capacity uint u0)
(define-data-var total-installations uint u0)

;; Data Maps

;; Property information
(define-map Properties
  { property-id: uint }
  {
    owner: principal,
    address: (string-ascii 256),
    property-type: (string-ascii 20), ;; residential, commercial
    created-at: uint
  }
)

;; Installation details
(define-map Installations
  { installation-id: uint }
  {
    property-id: uint,
    installer: principal,
    system-capacity: uint, ;; in watts
    panel-count: uint,
    panel-type: (string-ascii 50),
    inverter-type: (string-ascii 50),
    installation-date: uint,
    estimated-annual-production: uint, ;; in kWh
    status: uint,
    installer-verified: bool,
    inspector-verified: bool,
    utility-verified: bool,
    created-at: uint
  }
)

;; Performance tracking
(define-map InstallationPerformance
  { installation-id: uint, month: uint, year: uint }
  {
    energy-produced: uint, ;; in kWh
    system-efficiency: uint, ;; percentage (0-100)
    uptime-percentage: uint,
    recorded-at: uint
  }
)

;; Authorized verifiers
(define-map AuthorizedInspectors
  { inspector: principal }
  { authorized: bool, added-at: uint }
)

(define-map AuthorizedUtilities
  { utility: principal }
  { authorized: bool, added-at: uint }
)

;; Installation by property lookup
(define-map PropertyInstallations
  { property-id: uint }
  { installation-id: uint }
)

;; Installer statistics
(define-map InstallerStats
  { installer: principal }
  {
    total-installations: uint,
    total-capacity: uint,
    verified-installations: uint
  }
)

;; Read-only functions

;; Get installation details
(define-read-only (get-installation (installation-id uint))
  (map-get? Installations { installation-id: installation-id })
)

;; Get property details
(define-read-only (get-property (property-id uint))
  (map-get? Properties { property-id: property-id })
)

;; Get installation performance
(define-read-only (get-performance (installation-id uint) (month uint) (year uint))
  (map-get? InstallationPerformance { installation-id: installation-id, month: month, year: year })
)

;; Get installer statistics
(define-read-only (get-installer-stats (installer principal))
  (map-get? InstallerStats { installer: installer })
)

;; Get total system statistics
(define-read-only (get-system-stats)
  {
    total-installations: (var-get total-installations),
    total-capacity: (var-get total-capacity),
    next-installation-id: (var-get next-installation-id)
  }
)

;; Check if installer is authorized
(define-read-only (is-authorized-inspector (inspector principal))
  (default-to false (get authorized (map-get? AuthorizedInspectors { inspector: inspector })))
)

;; Check if utility is authorized
(define-read-only (is-authorized-utility (utility principal))
  (default-to false (get authorized (map-get? AuthorizedUtilities { utility: utility })))
)

;; Get installation by property
(define-read-only (get-installation-by-property (property-id uint))
  (map-get? PropertyInstallations { property-id: property-id })
)

;; Get installation verification status
(define-read-only (get-verification-status (installation-id uint))
  (match (map-get? Installations { installation-id: installation-id })
    installation (some {
      installer-verified: (get installer-verified installation),
      inspector-verified: (get inspector-verified installation),
      utility-verified: (get utility-verified installation),
      status: (get status installation)
    })
    none
  )
)

;; Public functions

;; Register a new property
(define-public (register-property (owner principal) (address (string-ascii 256)) (property-type (string-ascii 20)))
  (let (
    (property-id (var-get next-installation-id))
  )
    (asserts! (> (len address) u0) ERR_INVALID_PARAMS)
    (asserts! (or (is-eq property-type "residential") (is-eq property-type "commercial")) ERR_INVALID_PARAMS)
    
    (map-set Properties
      { property-id: property-id }
      {
        owner: owner,
        address: address,
        property-type: property-type,
        created-at: stacks-block-height
      }
    )
    
    (var-set next-installation-id (+ property-id u1))
    (ok property-id)
  )
)

;; Register a solar installation
(define-public (register-installation 
    (property-id uint)
    (system-capacity uint)
    (panel-count uint)
    (panel-type (string-ascii 50))
    (inverter-type (string-ascii 50))
    (estimated-annual-production uint)
  )
  (let (
    (installation-id (var-get next-installation-id))
    (installer tx-sender)
  )
    ;; Validate inputs
    (asserts! (> system-capacity u0) ERR_INVALID_PARAMS)
    (asserts! (> panel-count u0) ERR_INVALID_PARAMS)
    (asserts! (> (len panel-type) u0) ERR_INVALID_PARAMS)
    (asserts! (> (len inverter-type) u0) ERR_INVALID_PARAMS)
    (asserts! (> estimated-annual-production u0) ERR_INVALID_PARAMS)
    
    ;; Check property exists
    (asserts! (is-some (map-get? Properties { property-id: property-id })) ERR_NOT_FOUND)
    
    ;; Check property doesn't already have installation
    (asserts! (is-none (map-get? PropertyInstallations { property-id: property-id })) ERR_ALREADY_EXISTS)
    
    ;; Create installation record
    (map-set Installations
      { installation-id: installation-id }
      {
        property-id: property-id,
        installer: installer,
        system-capacity: system-capacity,
        panel-count: panel-count,
        panel-type: panel-type,
        inverter-type: inverter-type,
        installation-date: stacks-block-height,
        estimated-annual-production: estimated-annual-production,
        status: STATUS_REGISTERED,
        installer-verified: true,
        inspector-verified: false,
        utility-verified: false,
        created-at: stacks-block-height
      }
    )
    
    ;; Link property to installation
    (map-set PropertyInstallations
      { property-id: property-id }
      { installation-id: installation-id }
    )
    
    ;; Update installer stats
    (let (
      (current-stats (default-to 
        { total-installations: u0, total-capacity: u0, verified-installations: u0 }
        (map-get? InstallerStats { installer: installer })
      ))
    )
      (map-set InstallerStats
        { installer: installer }
        {
          total-installations: (+ (get total-installations current-stats) u1),
          total-capacity: (+ (get total-capacity current-stats) system-capacity),
          verified-installations: (get verified-installations current-stats)
        }
      )
    )
    
    ;; Update global stats
    (var-set total-installations (+ (var-get total-installations) u1))
    (var-set total-capacity (+ (var-get total-capacity) system-capacity))
    (var-set next-installation-id (+ installation-id u1))
    
    (ok installation-id)
  )
)

;; Inspector verification
(define-public (inspector-verify (installation-id uint))
  (let (
    (installation-opt (map-get? Installations { installation-id: installation-id }))
  )
    ;; Check inspector is authorized
    (asserts! (is-authorized-inspector tx-sender) ERR_UNAUTHORIZED)
    
    ;; Check installation exists
    (asserts! (is-some installation-opt) ERR_NOT_FOUND)
    
    (let (
      (installation (unwrap-panic installation-opt))
    )
      ;; Check not already verified by inspector
      (asserts! (not (get inspector-verified installation)) ERR_ALREADY_VERIFIED)
      
      ;; Update installation with inspector verification
      (map-set Installations
        { installation-id: installation-id }
        (merge installation {
          inspector-verified: true,
          status: STATUS_INSPECTOR_VERIFIED
        })
      )
      
      (ok true)
    )
  )
)

;; Utility verification
(define-public (utility-verify (installation-id uint))
  (let (
    (installation-opt (map-get? Installations { installation-id: installation-id }))
  )
    ;; Check utility is authorized
    (asserts! (is-authorized-utility tx-sender) ERR_UNAUTHORIZED)
    
    ;; Check installation exists
    (asserts! (is-some installation-opt) ERR_NOT_FOUND)
    
    (let (
      (installation (unwrap-panic installation-opt))
    )
      ;; Check not already verified by utility
      (asserts! (not (get utility-verified installation)) ERR_ALREADY_VERIFIED)
      
      ;; Check inspector has verified first
      (asserts! (get inspector-verified installation) ERR_INSUFFICIENT_VERIFICATION)
      
      ;; Update installation with utility verification
      (map-set Installations
        { installation-id: installation-id }
        (merge installation {
          utility-verified: true,
          status: STATUS_FULLY_VERIFIED
        })
      )
      
      ;; Update installer verified count
      (let (
        (installer (get installer installation))
        (current-stats (unwrap-panic (map-get? InstallerStats { installer: installer })))
      )
        (map-set InstallerStats
          { installer: installer }
          (merge current-stats {
            verified-installations: (+ (get verified-installations current-stats) u1)
          })
        )
      )
      
      (ok true)
    )
  )
)

;; Record installation performance
(define-public (record-performance 
    (installation-id uint) 
    (month uint) 
    (year uint) 
    (energy-produced uint)
    (system-efficiency uint)
    (uptime-percentage uint)
  )
  (let (
    (installation-opt (map-get? Installations { installation-id: installation-id }))
  )
    ;; Validate parameters
    (asserts! (and (>= month u1) (<= month u12)) ERR_INVALID_PARAMS)
    (asserts! (> year u2020) ERR_INVALID_PARAMS)
    (asserts! (<= system-efficiency u100) ERR_INVALID_PARAMS)
    (asserts! (<= uptime-percentage u100) ERR_INVALID_PARAMS)
    
    ;; Check installation exists
    (asserts! (is-some installation-opt) ERR_NOT_FOUND)
    
    (let (
      (installation (unwrap-panic installation-opt))
    )
      ;; Check caller is installer or authorized verifier
      (asserts! (or 
        (is-eq tx-sender (get installer installation))
        (is-authorized-inspector tx-sender)
        (is-authorized-utility tx-sender)
      ) ERR_UNAUTHORIZED)
      
      ;; Record performance data
      (map-set InstallationPerformance
        { installation-id: installation-id, month: month, year: year }
        {
          energy-produced: energy-produced,
          system-efficiency: system-efficiency,
          uptime-percentage: uptime-percentage,
          recorded-at: stacks-block-height
        }
      )
      
      (ok true)
    )
  )
)

;; Admin functions (contract owner only)

;; Add authorized inspector
(define-public (add-authorized-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set AuthorizedInspectors
      { inspector: inspector }
      { authorized: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Remove authorized inspector
(define-public (remove-authorized-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set AuthorizedInspectors
      { inspector: inspector }
      { authorized: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Add authorized utility
(define-public (add-authorized-utility (utility principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set AuthorizedUtilities
      { utility: utility }
      { authorized: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Remove authorized utility
(define-public (remove-authorized-utility (utility principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set AuthorizedUtilities
      { utility: utility }
      { authorized: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; title: installation-registry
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

