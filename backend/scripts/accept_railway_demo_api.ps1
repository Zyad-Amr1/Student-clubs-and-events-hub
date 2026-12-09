[CmdletBinding()]
param(
    [string]$ApiRoot = 'https://student-clubs-and-events-hub-production.up.railway.app',
    [string]$CredentialFile = (Join-Path $env:LOCALAPPDATA 'CampusConnect-Cloud-Migration-P0-20261209\demo-accounts.clixml'),
    [string]$RunId = ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')),
    [string]$StudentAffairsEmail = 'studentaffairs@ecu.edu.eg',
    [string]$ClubAdminEmail,
    [string]$StudentAEmail,
    [string]$StudentBEmail,
    [string]$StudentCEmail,
    [SecureString]$StudentAffairsPassword
)

$ErrorActionPreference = 'Stop'
$expectedHost = 'student-clubs-and-events-hub-production.up.railway.app'
$apiUri = [Uri]$ApiRoot
if ($apiUri.Scheme -ne 'https' -or $apiUri.Host -ine $expectedHost -or $apiUri.AbsolutePath -ne '/') {
    throw 'Refusing to send credentials or demo activity to a non-production or non-HTTPS URL.'
}
if ($RunId -notmatch '^[A-Za-z0-9_-]{1,32}$') {
    throw 'RunId must contain 1-32 letters, digits, underscores, or hyphens.'
}
if (-not (Test-Path -LiteralPath $CredentialFile -PathType Leaf)) {
    throw 'The private synthetic-account credential file was not found.'
}

function Invoke-Api {
    param(
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)][string]$Path,
        [string]$Token,
        [object]$Body
    )

    $request = @{
        Method = $Method
        Uri = $ApiRoot.TrimEnd('/') + $Path
        TimeoutSec = 30
        ErrorAction = 'Stop'
        UseBasicParsing = $true
    }
    if ($Token) { $request.Headers = @{ Authorization = 'Bearer ' + $Token } }
    if ($null -ne $Body) {
        $request.ContentType = 'application/json'
        $request.Body = ConvertTo-Json -InputObject $Body -Depth 12 -Compress
    }

    try {
        $response = Invoke-WebRequest @request
        $data = $null
        if (-not [string]::IsNullOrWhiteSpace([string]$response.Content)) {
            try { $data = ConvertFrom-Json -InputObject $response.Content }
            catch { throw 'The API returned an unreadable response.' }
        }
        return [pscustomobject]@{ Status = [int]$response.StatusCode; Data = $data }
    }
    catch {
        $status = 0
        $httpResponse = $_.Exception.Response
        if ($null -ne $httpResponse -and $null -ne $httpResponse.StatusCode) {
            $status = [int]$httpResponse.StatusCode
        }
        return [pscustomobject]@{ Status = $status; Data = $null }
    }
}

function Require-Status {
    param(
        [Parameter(Mandatory)]$Response,
        [Parameter(Mandatory)][int]$Expected,
        [Parameter(Mandatory)][string]$Operation
    )
    if ($Response.Status -ne $Expected) {
        throw ("{0} failed (HTTP {1}); no response body or credential values were emitted." -f $Operation, $Response.Status)
    }
}

function Find-SyntheticAccount {
    param([object[]]$Accounts, [string]$Email, [string[]]$Labels, [string]$Role)
    $matches = @()
    if ($Email) {
        $matches = @($Accounts | Where-Object { [string]$_.email -ieq $Email })
    }
    else {
        $matches = @($Accounts | Where-Object {
            $label = [string]$_.label
            $name = [string]$_.full_name
            @($Labels | Where-Object { $label -ieq $_ -or $name -ieq $_ }).Count -gt 0
        })
    }
    if ($matches.Count -ne 1) {
        throw ("Could not identify exactly one synthetic {0} account in the protected file. Supply its email with the matching script parameter." -f $Role)
    }
    if (-not $matches[0].password -or $matches[0].password.GetType().FullName -ne 'System.Security.SecureString') {
        throw ("The protected {0} account does not contain a Windows-protected password." -f $Role)
    }
    return $matches[0]
}

function Convert-ProtectedPassword {
    param([SecureString]$Value)
    return (New-Object System.Net.NetworkCredential('', $Value)).Password
}

function New-VerifiedSession {
    param([string]$Email, [string]$Password, [string]$AccountType, [string]$Label)
    $login = Invoke-Api -Method Post -Path '/api/v1/auth/login' -Body @{
        email = $Email
        password = $Password
    }
    Require-Status $login 200 "$Label sign-in"
    $token = [string]$login.Data.access_token
    if ([string]::IsNullOrWhiteSpace($token)) { throw "$Label sign-in returned no session token." }
    [void]$script:tokens.Add($token)

    $headers = @{ Authorization = 'Bearer ' + $token }
    $profile = Invoke-Api -Method Get -Path '/api/v1/auth/me' -Token $token
    Require-Status $profile 200 "$Label identity check"
    if ($profile.Data.email -ine $Email -or $profile.Data.account_type -ne $AccountType) {
        throw "$Label identity or role did not match the expected account."
    }
    return [pscustomobject]@{ Token = $token; Profile = $profile.Data; Headers = $headers }
}

function Get-EventForUser {
    param([string]$Token, [string]$EventId, [string]$Label)
    $result = Invoke-Api -Method Get -Path '/api/v1/me/reservations' -Token $Token
    Require-Status $result 200 "$Label calendar API"
    return @($result.Data.reservations | Where-Object { $_.event_id -eq $EventId })
}

$health = Invoke-Api -Method Get -Path '/api/v1/health/db'
Require-Status $health 200 'Railway database healthcheck'
if ($health.Data.status -ne 'ok') { throw 'Railway database healthcheck did not return ready.' }

$accounts = @(Import-Clixml -LiteralPath $CredentialFile)
if ($accounts.Count -ne 4) {
    throw 'The protected credential file must contain the four synthetic demo Students.'
}
$adminAccount = Find-SyntheticAccount $accounts $ClubAdminEmail @('Club Admin', 'Demo Club Admin') 'Club Admin'
$studentAAccount = Find-SyntheticAccount $accounts $StudentAEmail @('Student A', 'Demo Student A') 'Student A'
$studentBAccount = Find-SyntheticAccount $accounts $StudentBEmail @('Student B', 'Demo Student B') 'Student B'
$studentCAccount = Find-SyntheticAccount $accounts $StudentCEmail @('Student C', 'Demo Student C') 'Student C'
$selectedEmails = @(
    [string]$adminAccount.email,
    [string]$studentAAccount.email,
    [string]$studentBAccount.email,
    [string]$studentCAccount.email
)
if (@($selectedEmails | Sort-Object -Unique).Count -ne 4) {
    throw 'The four synthetic demo roles must use four distinct accounts.'
}

if (-not $StudentAffairsPassword) {
    $StudentAffairsPassword = Read-Host 'Existing Student Affairs password (input is hidden)' -AsSecureString
}
if ($StudentAffairsPassword.Length -lt 1) { throw 'Student Affairs password is required.' }

$script:tokens = [System.Collections.Generic.List[string]]::new()
$adminPassword = $null
$studentAPassword = $null
$studentBPassword = $null
$studentCPassword = $null
$affairsPassword = $null
$admin = $null
$affairs = $null
$studentA = $null
$studentB = $null
$studentC = $null
$event = $null

try {
    $adminPassword = Convert-ProtectedPassword $adminAccount.password
    $studentAPassword = Convert-ProtectedPassword $studentAAccount.password
    $studentBPassword = Convert-ProtectedPassword $studentBAccount.password
    $studentCPassword = Convert-ProtectedPassword $studentCAccount.password
    $affairsPassword = Convert-ProtectedPassword $StudentAffairsPassword

    $admin = New-VerifiedSession ([string]$adminAccount.email) $adminPassword 'student' 'Club Admin'
    $affairs = New-VerifiedSession $StudentAffairsEmail $affairsPassword 'student_affairs' 'Student Affairs'
    $studentA = New-VerifiedSession ([string]$studentAAccount.email) $studentAPassword 'student' 'Student A'
    $studentB = New-VerifiedSession ([string]$studentBAccount.email) $studentBPassword 'student' 'Student B'
    $studentC = New-VerifiedSession ([string]$studentCAccount.email) $studentCPassword 'student' 'Student C'

    $affairsRole = Invoke-Api -Method Get -Path '/api/v1/auth/student-affairs' -Token $affairs.Token
    Require-Status $affairsRole 200 'Student Affairs permission check'
    $adminClubs = Invoke-Api -Method Get -Path '/api/v1/auth/club-admin/clubs' -Token $admin.Token
    Require-Status $adminClubs 200 'Club Admin permission check'
    $managedAiesec = @($adminClubs.Data.clubs | Where-Object { $_.name -eq 'AIESEC' })
    if ($managedAiesec.Count -ne 1) {
        throw 'The synthetic Club Admin must have an active AIESEC assignment before acceptance; no demo event was created.'
    }
    $clubId = [string]$managedAiesec[0].id

    $studentAffairsOnly = Invoke-Api -Method Get -Path '/api/v1/student-affairs/events/pending?page=1&page_size=20' -Token $studentA.Token
    Require-Status $studentAffairsOnly 403 'Student Affairs route denial for Student'
    $adminAffairsOnly = Invoke-Api -Method Get -Path '/api/v1/student-affairs/events/pending?page=1&page_size=20' -Token $admin.Token
    Require-Status $adminAffairsOnly 403 'Student Affairs route denial for Club Admin'
    $studentOnly = Invoke-Api -Method Get -Path '/api/v1/clubs?page=1&page_size=20' -Token $affairs.Token
    Require-Status $studentOnly 403 'Student route denial for Student Affairs'
    $studentAdminOnly = Invoke-Api -Method Get -Path '/api/v1/auth/club-admin/clubs' -Token $studentA.Token
    Require-Status $studentAdminOnly 403 'Club Admin permission denial for Student'

    $clubPage = Invoke-Api -Method Get -Path '/api/v1/clubs?page=1&page_size=100' -Token $studentA.Token
    Require-Status $clubPage 200 'Student club discovery'
    $expectedClubs = @(
        'INNOVATRONICS', 'IEEE Student Branch', 'Enactus', 'AIESEC',
        'Cybersecurity and Digital Safety Society', 'Campus Sports and Recreation',
        'Campus Creative Arts Collective', 'Campus Automotive Engineering Society',
        'Campus Music and Performance Collective'
    )
    $clubs = @($clubPage.Data.clubs)
    foreach ($expectedName in $expectedClubs) {
        if (@($clubs | Where-Object { $_.name -eq $expectedName }).Count -ne 1) {
            throw "Expected active club '$expectedName' is not available to Students."
        }
    }

    $galleryCount = 0
    $logoCount = 0
    $upcomingCount = 0
    $now = [DateTimeOffset]::UtcNow
    foreach ($club in $clubs) {
        if (-not [string]::IsNullOrWhiteSpace([string]$club.logo_url)) { $logoCount++ }
        $details = Invoke-Api -Method Get -Path ("/api/v1/clubs/{0}" -f $club.id) -Token $studentA.Token
        Require-Status $details 200 'Public club details'
        $upcomingCount += @($details.Data.events | Where-Object { [DateTimeOffset]$_.starts_at -gt $now }).Count

        $gallery = Invoke-Api -Method Get -Path ("/api/v1/clubs/{0}/gallery" -f $club.id) -Token $studentA.Token
        Require-Status $gallery 200 'Public club gallery'
        foreach ($image in @($gallery.Data.images)) {
            $url = [string]$image.image_url
            if ($url -notmatch '^data:image/(png|jpeg);base64,') {
                throw 'A gallery entry was missing its approved inline image payload.'
            }
            $encoded = $url.Substring($url.IndexOf(',') + 1)
            if ([Convert]::FromBase64String($encoded).Length -eq 0) {
                throw 'A gallery image payload was empty.'
            }
            $galleryCount++
        }
    }
    if ($logoCount -lt 1) { throw 'No uploaded club logo was visible to Students.' }
    if ($galleryCount -lt 24) { throw "Expected at least 24 reviewed gallery images; found $galleryCount." }
    if ($upcomingCount -lt 15) { throw "Expected at least 15 published upcoming catalogue events; found $upcomingCount." }

    $managerList = Invoke-Api -Method Get -Path ("/api/v1/clubs/{0}/events?page=1&page_size=100" -f $clubId) -Token $admin.Token
    Require-Status $managerList 200 'Club Admin event list'
    $title = "CampusConnect Acceptance $RunId"
    if (@($managerList.Data.events | Where-Object { $_.title -eq $title }).Count -gt 0) {
        throw 'This RunId already has an event on the assigned club. Choose a new RunId; no records were changed.'
    }

    $startAt = [DateTimeOffset]::UtcNow.AddDays(4)
    $endAt = $startAt.AddHours(2)
    $draftResponse = Invoke-Api -Method Post -Path ("/api/v1/clubs/{0}/events" -f $clubId) -Token $admin.Token -Body @{
        title = $title
        description = 'Capacity-one release acceptance event for the synthetic CampusConnect demo accounts.'
        venue = 'Engineering Lab'
        starts_at = $startAt.ToString('o')
        ends_at = $endAt.ToString('o')
        seat_capacity = 1
    }
    Require-Status $draftResponse 201 'Club Admin event creation'
    $event = $draftResponse.Data
    if ($event.approval_status -ne 'draft' -or $event.is_published) {
        throw 'New event did not start as an unpublished draft.'
    }

    $submitted = Invoke-Api -Method Post -Path ("/api/v1/clubs/{0}/events/{1}/submit" -f $clubId, $event.id) -Token $admin.Token
    Require-Status $submitted 200 'Club Admin event submission'
    if ($submitted.Data.approval_status -ne 'pending' -or $submitted.Data.is_published) {
        throw 'Submitted event was not pending and unpublished.'
    }
    $pending = Invoke-Api -Method Get -Path '/api/v1/student-affairs/events/pending?page=1&page_size=100' -Token $affairs.Token
    Require-Status $pending 200 'Student Affairs event queue'
    if (@($pending.Data.events | Where-Object { $_.id -eq $event.id }).Count -ne 1) {
        throw 'The submitted event was not present in the Student Affairs approval queue.'
    }
    $approved = Invoke-Api -Method Post -Path ("/api/v1/student-affairs/events/{0}/review" -f $event.id) -Token $affairs.Token -Body @{ decision = 'approve' }
    Require-Status $approved 200 'Student Affairs event approval'
    if ($approved.Data.approval_status -ne 'approved' -or -not $approved.Data.is_published) {
        throw 'Approved event did not become published.'
    }
    $published = Invoke-Api -Method Get -Path ("/api/v1/clubs/{0}" -f $clubId) -Token $studentA.Token
    Require-Status $published 200 'Published event discovery'
    if (@($published.Data.events | Where-Object { $_.id -eq $event.id }).Count -ne 1) {
        throw 'Students could not see the newly approved upcoming event.'
    }

    $aReservation = Invoke-Api -Method Post -Path ("/api/v1/events/{0}/reservations" -f $event.id) -Token $studentA.Token
    Require-Status $aReservation 201 'Student A first seat reservation'
    if ($aReservation.Data.status -ne 'confirmed') { throw 'Student A did not receive the available seat.' }
    $bReservation = Invoke-Api -Method Post -Path ("/api/v1/events/{0}/reservations" -f $event.id) -Token $studentB.Token
    Require-Status $bReservation 201 'Student B waitlist reservation'
    if ($bReservation.Data.status -ne 'waitlisted' -or $bReservation.Data.waitlist_position -ne 1) {
        throw 'Student B did not receive FIFO waitlist position one.'
    }
    $cReservation = Invoke-Api -Method Post -Path ("/api/v1/events/{0}/reservations" -f $event.id) -Token $studentC.Token
    Require-Status $cReservation 201 'Student C waitlist reservation'
    if ($cReservation.Data.status -ne 'waitlisted' -or $cReservation.Data.waitlist_position -ne 2) {
        throw 'Student C did not receive FIFO waitlist position two.'
    }
    $cancel = Invoke-Api -Method Delete -Path ("/api/v1/events/{0}/reservations" -f $event.id) -Token $studentA.Token
    Require-Status $cancel 204 'Student A reservation cancellation'

    if ((Get-EventForUser $studentA.Token ([string]$event.id) 'Student A').Count -ne 0) {
        throw 'Cancelled Student A reservation remained in the My Events API feed.'
    }
    $bCalendar = Get-EventForUser $studentB.Token ([string]$event.id) 'Student B'
    $cCalendar = Get-EventForUser $studentC.Token ([string]$event.id) 'Student C'
    if ($bCalendar.Count -ne 1 -or $bCalendar[0].status -ne 'confirmed') {
        throw 'Promoted Student B event was missing from the confirmed My Events API feed.'
    }
    if ($cCalendar.Count -ne 1 -or $cCalendar[0].status -ne 'waitlisted' -or $cCalendar[0].waitlist_position -ne 1) {
        throw 'Student C did not advance to waitlist position one in the My Events API feed.'
    }

    Write-Output ("Live API acceptance passed: {0} required clubs, {1} gallery images, {2} existing upcoming events, event approval, capacity-one FIFO promotion, and My Events API feeds. Credentials and tokens were not emitted." -f $expectedClubs.Count, $galleryCount, $upcomingCount)
}
finally {
    foreach ($token in $script:tokens) {
        try { [void](Invoke-Api -Method Post -Path '/api/v1/auth/logout' -Token $token) } catch { }
    }
    $adminPassword = $null
    $studentAPassword = $null
    $studentBPassword = $null
    $studentCPassword = $null
    $affairsPassword = $null
    $StudentAffairsPassword = $null
    $admin = $null
    $affairs = $null
    $studentA = $null
    $studentB = $null
    $studentC = $null
    $tokens = $null
}
