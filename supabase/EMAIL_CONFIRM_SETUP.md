# Email confirm after signup — turned OFF for Sheetal

The app **does not** use a verify-email step after register.
After signup the customer is signed in and goes to home.

## Supabase setting (required)

Dashboard → **Authentication** → **Providers** → **Email**

- **Confirm email** → **OFF**

If this stays ON, signup may not return a session and sign-in can fail with “email not confirmed”.

## Forgot password

Still uses the email the customer registered with. They should use a real inbox so reset mails arrive.
