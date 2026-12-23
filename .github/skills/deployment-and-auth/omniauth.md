# OmniAuth and sign-in

Part of the [deployment-and-auth skill](SKILL.md).

- [`config/authentication/auth_config.yml`](../../../config/authentication/auth_config.yml), loaded per environment by `config_for` into `Rails.configuration.auth_config` (`config/application.rb`). `omniauth_providers` lists the enabled providers; `<provider>_text`/`<provider>_icon` customise the sign-in button. Icon files are read from `config/authentication/icons/`.
- `config/initializers/devise.rb` registers each listed provider (`developer`; `saml` merging `credentials.saml`; `entra_id` from `credentials.entra_id`). `User` is `devise … :omniauthable`.
- `Users::OmniauthCallbacksController#all` (aliased per provider) calls `User.from_omniauth`, which finds or creates by `provider` + `uid`, sets email and a random password, then calls `from_developer` / `from_saml` / `from_entra_id`.
- **New provider:** add its gem and a block in `devise.rb` reading credentials, a `when` branch plus `from_<provider>` in `User.from_omniauth`, an `alias <provider> all` in the callbacks controller, and docs in `docs-site/docs/configuration/authentication.md`.
- **Local password sign-in** is the `password_authentication_enabled` application setting (default `true`, via `Irida::CurrentSettings`); `SessionsController` blocks password sign-in when it's off. `allow_signup?` also requires it.
- **Tests:** `OmniauthIntegrationTestCase` (`test/omniauth_integration_test_case.rb`) uses `OmniAuth.config.test_mode` and `mock_auth` from `test/test_helpers/omniauth_helpers.rb`. The test environment enables `developer`, `saml` and `entra_id`.
- Deployments replace `auth_config.yml` (and may add icons). Code and tests must not assume the committed provider list: handle some providers, none (local login only), or no local login.
