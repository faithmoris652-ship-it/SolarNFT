;; SolarNFT Certificates Contract
;; Manages NFT certificates for verified solar installations

;; Constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_PARAMS (err u103))
(define-constant ERR_NOT_OWNER (err u104))
(define-constant ERR_ALREADY_MINTED (err u105))
(define-constant ERR_INSUFFICIENT_VERIFICATION (err u106))
(define-constant ERR_TRANSFER_RESTRICTED (err u107))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Certificate type constants
(define-constant CERT_TYPE_BASIC u1)
(define-constant CERT_TYPE_VERIFIED u2)
(define-constant CERT_TYPE_PREMIUM u3)
(define-constant CERT_TYPE_ACHIEVEMENT u4)

;; Achievement constants
(define-constant ACHIEVEMENT_FIRST_INSTALL u1)
(define-constant ACHIEVEMENT_HIGH_CAPACITY u2)
(define-constant ACHIEVEMENT_PERFORMANCE_MILESTONE u3)
(define-constant ACHIEVEMENT_COMMUNITY_LEADER u4)

;; Data Variables
(define-data-var next-certificate-id uint u1)
(define-data-var total-certificates uint u0)
(define-data-var contract-name (string-ascii 32) "SolarNFT Certificates")
(define-data-var contract-symbol (string-ascii 8) "SOLARNFT")
(define-data-var base-token-uri (string-ascii 256) "https://api.solarnft.com/metadata/")

;; Data Maps

;; Core NFT data
(define-map Certificates
  { certificate-id: uint }
  {
    installation-id: uint,
    owner: principal,
    certificate-type: uint,
    achievement-type: (optional uint),
    metadata-uri: (string-ascii 512),
    verification-level: uint,
    minted-at: uint,
    last-updated: uint
  }
)

;; Installation to certificate mapping (one-to-one for basic certs)
(define-map InstallationCertificates
  { installation-id: uint }
  { certificate-id: uint }
)

;; Achievement tracking
(define-map UserAchievements
  { user: principal, achievement-type: uint }
  { earned: bool, earned-at: uint, certificate-id: uint }
)

;; Certificate metadata
(define-map CertificateMetadata
  { certificate-id: uint }
  {
    title: (string-ascii 128),
    description: (string-ascii 512),
    image-uri: (string-ascii 512),
    attributes: (string-ascii 1024), ;; JSON string of attributes
    rarity: (string-ascii 20)
  }
)

;; Transfer restrictions
(define-map TransferRestrictions
  { certificate-id: uint }
  { restricted: bool, reason: (string-ascii 128) }
)

;; User statistics
(define-map UserStats
  { user: principal }
  {
    total-certificates: uint,
    basic-certificates: uint,
    verified-certificates: uint,
    premium-certificates: uint,
    achievement-certificates: uint
  }
)

;; SIP-009 Required Functions

;; Get last token ID
(define-read-only (get-last-token-id)
  (ok (- (var-get next-certificate-id) u1))
)

;; Get token URI
(define-read-only (get-token-uri (certificate-id uint))
  (match (map-get? Certificates { certificate-id: certificate-id })
    certificate (ok (some (get metadata-uri certificate)))
    (ok none)
  )
)

;; Get token owner
(define-read-only (get-owner (certificate-id uint))
  (ok (map-get? Certificates { certificate-id: certificate-id }))
)

;; Transfer function
(define-public (transfer (certificate-id uint) (sender principal) (recipient principal))
  (let (
    (certificate-opt (map-get? Certificates { certificate-id: certificate-id }))
  )
    ;; Validate certificate exists
    (asserts! (is-some certificate-opt) ERR_NOT_FOUND)
    
    (let (
      (certificate (unwrap-panic certificate-opt))
      (current-owner (get owner certificate))
    )
      ;; Check sender is current owner
      (asserts! (is-eq sender current-owner) ERR_NOT_OWNER)
      
      ;; Check sender is calling function or authorized
      (asserts! (or (is-eq tx-sender sender) (is-eq tx-sender current-owner)) ERR_UNAUTHORIZED)
      
      ;; Check for transfer restrictions
      (let (
        (restriction-opt (map-get? TransferRestrictions { certificate-id: certificate-id }))
      )
        (asserts! (not (default-to false (get restricted restriction-opt))) ERR_TRANSFER_RESTRICTED)
      )
      
      ;; Update certificate owner
      (map-set Certificates
        { certificate-id: certificate-id }
        (merge certificate { owner: recipient, last-updated: stacks-block-height })
      )
      
      ;; Update sender stats
      (update-user-stats-on-transfer sender certificate-id false)
      
      ;; Update recipient stats
      (update-user-stats-on-transfer recipient certificate-id true)
      
      ;; Print transfer event
      (print {
        event: "transfer",
        certificate-id: certificate-id,
        sender: sender,
        recipient: recipient
      })
      
      (ok true)
    )
  )
)

;; Additional Read-only Functions

;; Get certificate details
(define-read-only (get-certificate (certificate-id uint))
  (map-get? Certificates { certificate-id: certificate-id })
)

;; Get certificate by installation
(define-read-only (get-certificate-by-installation (installation-id uint))
  (map-get? InstallationCertificates { installation-id: installation-id })
)

;; Get certificate metadata
(define-read-only (get-certificate-metadata (certificate-id uint))
  (map-get? CertificateMetadata { certificate-id: certificate-id })
)

;; Get user achievement
(define-read-only (get-user-achievement (user principal) (achievement-type uint))
  (map-get? UserAchievements { user: user, achievement-type: achievement-type })
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (default-to 
    { total-certificates: u0, basic-certificates: u0, verified-certificates: u0, 
      premium-certificates: u0, achievement-certificates: u0 }
    (map-get? UserStats { user: user })
  )
)

;; Get contract info
(define-read-only (get-contract-info)
  {
    name: (var-get contract-name),
    symbol: (var-get contract-symbol),
    total-certificates: (var-get total-certificates),
    base-uri: (var-get base-token-uri)
  }
)

;; Check if certificate is transferable
(define-read-only (is-certificate-transferable (certificate-id uint))
  (not (default-to false (get restricted (map-get? TransferRestrictions { certificate-id: certificate-id }))))
)

;; Private Helper Functions

;; Update user statistics on mint/transfer
(define-private (update-user-stats-on-transfer (user principal) (certificate-id uint) (is-receiving bool))
  (let (
    (certificate-opt (map-get? Certificates { certificate-id: certificate-id }))
  )
    (match certificate-opt
      certificate
      (let (
        (cert-type (get certificate-type certificate))
        (current-stats (get-user-stats user))
        (modifier (if is-receiving u1 u0))
        (negative-modifier (if (not is-receiving) u1 u0))
      )
        (map-set UserStats
          { user: user }
          {
            total-certificates: (if is-receiving 
              (+ (get total-certificates current-stats) u1)
              (- (get total-certificates current-stats) u1)),
            basic-certificates: (if (is-eq cert-type CERT_TYPE_BASIC)
              (if is-receiving 
                (+ (get basic-certificates current-stats) u1)
                (- (get basic-certificates current-stats) u1))
              (get basic-certificates current-stats)),
            verified-certificates: (if (is-eq cert-type CERT_TYPE_VERIFIED)
              (if is-receiving 
                (+ (get verified-certificates current-stats) u1)
                (- (get verified-certificates current-stats) u1))
              (get verified-certificates current-stats)),
            premium-certificates: (if (is-eq cert-type CERT_TYPE_PREMIUM)
              (if is-receiving 
                (+ (get premium-certificates current-stats) u1)
                (- (get premium-certificates current-stats) u1))
              (get premium-certificates current-stats)),
            achievement-certificates: (if (is-eq cert-type CERT_TYPE_ACHIEVEMENT)
              (if is-receiving 
                (+ (get achievement-certificates current-stats) u1)
                (- (get achievement-certificates current-stats) u1))
              (get achievement-certificates current-stats))
          }
        )
      )
      false ;; Certificate not found
    )
  )
)

;; Generate metadata URI
(define-private (generate-metadata-uri (certificate-id uint) (certificate-type uint))
  (concat 
    (var-get base-token-uri) 
    (concat 
      (uint-to-string certificate-id)
      (if (is-eq certificate-type CERT_TYPE_ACHIEVEMENT) ".json" ".json")
    )
  )
)

;; Convert uint to string (simple implementation)
(define-private (uint-to-string (value uint))
  ;; This is a simplified conversion - in a real implementation,
  ;; you would need a more robust uint-to-string function
  (if (< value u10)
    (if (is-eq value u0) "0"
    (if (is-eq value u1) "1"
    (if (is-eq value u2) "2"
    (if (is-eq value u3) "3"
    (if (is-eq value u4) "4"
    (if (is-eq value u5) "5"
    (if (is-eq value u6) "6"
    (if (is-eq value u7) "7"
    (if (is-eq value u8) "8"
    "9")))))))))
    "10+") ;; Simplified for values >= 10
)

;; Public Functions

;; Mint certificate for verified installation
(define-public (mint-installation-certificate 
    (installation-id uint) 
    (owner principal)
    (certificate-type uint)
    (verification-level uint)
  )
  (let (
    (certificate-id (var-get next-certificate-id))
  )
    ;; Validate certificate type
    (asserts! (and (>= certificate-type CERT_TYPE_BASIC) (<= certificate-type CERT_TYPE_PREMIUM)) ERR_INVALID_PARAMS)
    
    ;; Check installation doesn't already have certificate
    (asserts! (is-none (map-get? InstallationCertificates { installation-id: installation-id })) ERR_ALREADY_MINTED)
    
    ;; Validate verification level for certificate type
    (asserts! (or 
      (and (is-eq certificate-type CERT_TYPE_BASIC) (>= verification-level u1))
      (and (is-eq certificate-type CERT_TYPE_VERIFIED) (>= verification-level u2))
      (and (is-eq certificate-type CERT_TYPE_PREMIUM) (>= verification-level u3))
    ) ERR_INSUFFICIENT_VERIFICATION)
    
    (let (
      (metadata-uri (generate-metadata-uri certificate-id certificate-type))
    )
      ;; Create certificate
      (map-set Certificates
        { certificate-id: certificate-id }
        {
          installation-id: installation-id,
          owner: owner,
          certificate-type: certificate-type,
          achievement-type: none,
          metadata-uri: metadata-uri,
          verification-level: verification-level,
          minted-at: stacks-block-height,
          last-updated: stacks-block-height
        }
      )
      
      ;; Link installation to certificate
      (map-set InstallationCertificates
        { installation-id: installation-id }
        { certificate-id: certificate-id }
      )
      
      ;; Update user stats
      (update-user-stats-on-transfer owner certificate-id true)
      
      ;; Update global stats
      (var-set next-certificate-id (+ certificate-id u1))
      (var-set total-certificates (+ (var-get total-certificates) u1))
      
      ;; Print mint event
      (print {
        event: "mint",
        certificate-id: certificate-id,
        installation-id: installation-id,
        owner: owner,
        certificate-type: certificate-type
      })
      
      (ok certificate-id)
    )
  )
)

;; Mint achievement certificate
(define-public (mint-achievement-certificate 
    (recipient principal)
    (achievement-type uint)
    (title (string-ascii 128))
    (description (string-ascii 512))
  )
  (let (
    (certificate-id (var-get next-certificate-id))
  )
    ;; Validate achievement type
    (asserts! (and (>= achievement-type ACHIEVEMENT_FIRST_INSTALL) (<= achievement-type ACHIEVEMENT_COMMUNITY_LEADER)) ERR_INVALID_PARAMS)
    
    ;; Check user hasn't already earned this achievement
    (asserts! (is-none (map-get? UserAchievements { user: recipient, achievement-type: achievement-type })) ERR_ALREADY_EXISTS)
    
    (let (
      (metadata-uri (generate-metadata-uri certificate-id CERT_TYPE_ACHIEVEMENT))
    )
      ;; Create achievement certificate
      (map-set Certificates
        { certificate-id: certificate-id }
        {
          installation-id: u0, ;; No specific installation for achievements
          owner: recipient,
          certificate-type: CERT_TYPE_ACHIEVEMENT,
          achievement-type: (some achievement-type),
          metadata-uri: metadata-uri,
          verification-level: u0,
          minted-at: stacks-block-height,
          last-updated: stacks-block-height
        }
      )
      
      ;; Record achievement
      (map-set UserAchievements
        { user: recipient, achievement-type: achievement-type }
        { earned: true, earned-at: stacks-block-height, certificate-id: certificate-id }
      )
      
      ;; Set certificate metadata
      (map-set CertificateMetadata
        { certificate-id: certificate-id }
        {
          title: title,
          description: description,
          image-uri: metadata-uri,
          attributes: "{\"achievement_type\": \" ",
          rarity: "rare"
        }
      )
      
      ;; Achievement certificates are non-transferable by default
      (map-set TransferRestrictions
        { certificate-id: certificate-id }
        { restricted: true, reason: "Achievement certificates are soul-bound" }
      )
      
      ;; Update user stats
      (update-user-stats-on-transfer recipient certificate-id true)
      
      ;; Update global stats
      (var-set next-certificate-id (+ certificate-id u1))
      (var-set total-certificates (+ (var-get total-certificates) u1))
      
      ;; Print achievement event
      (print {
        event: "achievement",
        certificate-id: certificate-id,
        recipient: recipient,
        achievement-type: achievement-type
      })
      
      (ok certificate-id)
    )
  )
)

;; Update certificate metadata
(define-public (update-certificate-metadata 
    (certificate-id uint)
    (title (string-ascii 128))
    (description (string-ascii 512))
    (image-uri (string-ascii 512))
    (attributes (string-ascii 1024))
  )
  (let (
    (certificate-opt (map-get? Certificates { certificate-id: certificate-id }))
  )
    ;; Check certificate exists
    (asserts! (is-some certificate-opt) ERR_NOT_FOUND)
    
    ;; Only contract owner can update metadata
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Update metadata
    (map-set CertificateMetadata
      { certificate-id: certificate-id }
      {
        title: title,
        description: description,
        image-uri: image-uri,
        attributes: attributes,
        rarity: (default-to "common" (get rarity (map-get? CertificateMetadata { certificate-id: certificate-id })))
      }
    )
    
    (ok true)
  )
)

;; Admin functions

;; Set transfer restriction
(define-public (set-transfer-restriction (certificate-id uint) (restricted bool) (reason (string-ascii 128)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? Certificates { certificate-id: certificate-id })) ERR_NOT_FOUND)
    
    (map-set TransferRestrictions
      { certificate-id: certificate-id }
      { restricted: restricted, reason: reason }
    )
    
    (ok true)
  )
)

;; Update base token URI
(define-public (set-base-token-uri (new-uri (string-ascii 256)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set base-token-uri new-uri)
    (ok true)
  )
)

;; title: nft-certificates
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

