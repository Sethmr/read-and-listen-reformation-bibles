# Nothing app-specific: kotlinx.serialization and Media3 carry their own rules.

# Google Play Asset Delivery (the narration download) refers to an annotation of Play services that
# is not in the app and is not needed at run time: R8 is told not to stop on it (its own suggested
# rule, app/build/outputs/mapping/<variant>/missing_rules.txt, 2026-12-10).
-dontwarn com.google.android.gms.common.annotation.NoNullnessRewrite
