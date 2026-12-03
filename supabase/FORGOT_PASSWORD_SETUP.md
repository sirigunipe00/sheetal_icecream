# Forgot password setup (Sheetal customer app)

## 1) Supabase Dashboard

**Authentication → URL Configuration → Redirect URLs** — add:

```
sheetal://login-callback
```

Keep your existing Site URL as-is.

## 2) App (already wired in code)

- Deep link: `sheetal://login-callback` (Android + iOS)
- Sign in → **Forgot password?** → email → reset link
- Opening the link on the **same phone** opens the app → **Set new password**

## 3) How to test

1. Install a fresh build (deep links need a reinstall after native changes).
2. Open Sign In → Forgot password? → enter your account email.
3. On the **same device**, open the email and tap the link.
4. Set a new password → Sign in.

## Notes

- Default Supabase email uses a **link**, not a 6-digit OTP.
- Opening the link on a different device (e.g. desktop browser) usually fails with PKCE.
- Message is intentionally generic if the email is unknown (“If an account exists…”).
