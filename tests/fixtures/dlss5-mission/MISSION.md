@@template
Selected host: {{host}}. Launch model: {{model}}. Requested effort: {{effort}}.

You are running from a test package that declares the dlss5 mission at {{package_path}}, in {{package_dir}}.

{{part:task_instructions}}

### PLURI_BOT_NOTIFICATION_SLOT ###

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
Do nothing.
@@part startup_instructions
Stop.
@@part request


USER REQUEST
{{task_text}}
@@mode diagnosis:git-inspection-failed
@@part task_instructions
Do nothing.
@@part startup_instructions
Stop.
@@part request


USER REQUEST
{{task_text}}
