@@template
Selected host: {{host}}. Launch model: {{model}}. Requested effort: {{effort}}.

You are running from a test package that declares the dlss5 mission at {{package_path}}, in {{package_dir}}.

{{part:task_instructions}}

### PLURI_BOT_NOTIFICATION_SLOT ###

The instruction files of this test mission:
  - {{instruction:cleanup-boundary}}
  - {{instruction:settings-optimization}}
  - {{instruction:local-runtime-build}}
  - {{instruction:bootstrap-changes}}
This rule of the test mission points at {{instruction:cleanup-boundary}}, {{instruction:settings-optimization}}, {{instruction:local-runtime-build}} and {{instruction:bootstrap-changes}}.
The notes in {{game_notes_path}} lie between {{game_notes_begin_marker}} and {{game_notes_end_marker}}, and those in {{project_knowledge_path}} between {{project_knowledge_begin_marker}} and {{project_knowledge_end_marker}}.

{{stores}}

game_fingerprint: {{game_fingerprint}}
game_name: {{game_name}}
steam_appid: {{steam_appid}}
main_executables: {{main_executables}}
game_notes_path: {{game_notes_path}}
machine_notes_path: {{machine_notes_path}}
engine_file_path: {{engine_file_path}}
location_record_path: {{location_record_path}}
transaction_status: {{transaction_status}}
legacy_transaction_status: {{legacy_transaction_status}}
orphaned_transaction_markers: {{orphaned_transaction_markers}}
project_knowledge_path: {{project_knowledge_path}}
shared_agent_context_path: {{shared_agent_context_path}}
runtime_build_store: {{runtime_build_store}}
project_knowledge_status: {{project_knowledge_status}}
probe_status: {{probe_status}}
gpu_probe_status: {{gpu_probe_status}}
gpu_probe_path: {{gpu_probe_path}}
gpu_probe_evidence: {{gpu_probe_evidence}}
gpu: {{gpu}}
gpu_generation: {{gpu_generation}}
driver_version: {{driver_version}}
vram: {{vram}}
cpu: {{cpu}}
ram_mib: {{ram_mib}}
os: {{os}}
display_count: {{display_count}}
display_topology_status: {{display_topology_status}}
{{display_facts}}
bootstrap_version: {{bootstrap_version}}
bootstrap_engine_sha256: {{bootstrap_engine_sha256}}
mission_sha256: {{mission_sha256}}
session_mode: {{session_mode}}
diagnosis_reason: {{diagnosis_reason}}
diagnosis_evidence: {{diagnosis_evidence}}
transaction_preflight: {{transaction_preflight}}
git_repository: {{git_repository}}
updater_tracked: {{updater_tracked}}
session_snapshot_status: {{session_snapshot_status}}
session_snapshot_id: {{session_snapshot_id}}
expected_post_preflight_change: {{expected_post_preflight_change}}

{{part:startup_instructions}}{{part:request}}
@@mode default
@@part task_instructions
Do nothing.
@@part startup_instructions
Stop.
@@mode task
@@part task_instructions
Do nothing with the request below.
@@part startup_instructions
Stop.
@@part request


USER REQUEST
{{task_text}}
@@mode diagnosis:git-unavailable
@@part task_instructions
This is a DIAGNOSIS-ONLY session. Git was not found. Do nothing.
@@part startup_instructions
Stop.
@@part request


USER REQUEST
{{task_text}}
@@mode diagnosis:git-inspection-failed
@@part task_instructions
This is a DIAGNOSIS-ONLY session. Git could not inspect the repository. Do nothing.
@@part startup_instructions
Stop.
@@part request


USER REQUEST
{{task_text}}
