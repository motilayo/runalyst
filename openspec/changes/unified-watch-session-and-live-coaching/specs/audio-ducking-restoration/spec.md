## ADDED Requirements

### Requirement: Diagnosed Audio Session Lifecycle
Before the fix, `CompanionVoiceRelay` and `FeedbackDispatcher` SHALL be instrumented with `os_log` around every `setCategory` and `setActive` call, and the ducking failure SHALL be reproduced on the connected iPhone and Apple Watch.

#### Scenario: Reproduction Logged
- **WHEN** two KM announcements play during a test run with background music
- **THEN** the logs show which session stayed active between announcements

### Requirement: Robust Companion Relay Unducking
`CompanionVoiceRelay` SHALL configure the `.duckOthers` category only after confirming a headphone route, track utterances by UUID with a pending count, deactivate with `.notifyOthersOnDeactivation` once no utterances are pending, and retry deactivation with short backoff when the session reports busy.

#### Scenario: Announcement Completes
- **WHEN** a KM announcement finishes and no other utterance is pending
- **THEN** the audio session is deactivated and background audio returns to full volume

#### Scenario: No Headphones
- **WHEN** `speakIfHeadphonesConnected` finds no headphone route
- **THEN** it returns `false` without changing the audio session category or activation

#### Scenario: Busy on Deactivation
- **WHEN** deactivation throws a busy error
- **THEN** it is retried up to 3 times with 150ms backoff and the final failure is logged

### Requirement: Scoped Watch Audio Session
`FeedbackDispatcher` SHALL configure and activate the Watch `AVAudioSession` only for local Watch speech, never when relaying to the iPhone, and SHALL apply the same pending-count and busy-retry deactivation.

#### Scenario: Relay to iPhone
- **WHEN** a voice cue is relayed to the iPhone companion
- **THEN** the Watch audio session is not configured or activated
