# Generates contracts/ui_catalog.json — the single source for the control centre:
# texts (ar/en defaults), editable elements, actions, theme tokens, rules (with bounds) and screen coverage.
import json, collections
T = collections.OrderedDict()
def s(screen, key, ar, en, mx=160): T[f"{screen}.{key}"] = {"screen": screen, "ar": ar, "en": en, "max": mx}

# splash
s("splash","org_name","مؤسسة شعلة التعليمية","SHUELA Education")
s("splash","welcome","أهلاً بك","Welcome")
# auth
for k,a,e in [
 ("login_title","تسجيل الدخول","Sign in"),("email","البريد الإلكتروني","Email"),("password","كلمة المرور","Password"),
 ("forgot","نسيت كلمة المرور؟","Forgot password?"),("login_btn","تسجيل الدخول","Sign in"),("google","الدخول عبر Google","Continue with Google"),
 ("guest","الدخول كزائر","Continue as guest"),("no_account","ليس لدي حساب؟","Don't have an account?"),("create_account","إنشاء حساب","Create account"),
 ("register_title","إنشاء حساب","Create account"),("full_name","الاسم الرباعي كما سيظهر في الشهادة","Full four-part name (as on certificate)"),
 ("whatsapp","رقم واتساب","WhatsApp number"),("confirm_password","تأكيد كلمة المرور","Confirm password"),
 ("accept_terms_1","أوافق على ","I agree to the "),("terms_link","الشروط","Terms"),("and","و","and"),("privacy_link","سياسة الخصوصية","Privacy Policy"),
 ("register_btn","إنشاء الحساب","Create account"),("have_account","لدي حساب بالفعل؟","Already have an account?"),
 ("verify_title","تأكيد البريد الإلكتروني","Verify your email"),("verify_hint","أدخل الرمز المكوّن من 6 أرقام المرسل إلى","Enter the 6-digit code sent to"),
 ("verify_btn","تأكيد","Verify"),("resend","إعادة إرسال الرمز","Resend code"),("resend_in","إعادة الإرسال خلال","Resend in"),
 ("forgot_title","استعادة كلمة المرور","Reset password"),("forgot_hint","أدخل بريدك وسنرسل لك رمز الاستعادة","Enter your email and we'll send a reset code"),
 ("send_code","إرسال الرمز","Send code"),("code","الرمز","Code"),("new_password","كلمة المرور الجديدة","New password"),
 ("reset_btn","تغيير كلمة المرور","Change password"),("reset_done","تم تغيير كلمة المرور وإنهاء الجلسات الأخرى","Password changed and other sessions signed out"),
 ("google_not_ready","الدخول عبر Google غير مفعّل بعد","Google sign-in is not enabled yet"),
 ("guest_gate_title","سجّل للمتابعة","Sign in to continue"),("guest_gate_body","أنشئ حسابًا أو سجّل الدخول، ثم نكمل اشتراكك من حيث توقفت","Create an account or sign in and we'll continue right where you left off"),
 ("passwords_mismatch","كلمتا المرور غير متطابقتين","Passwords do not match"),("must_accept","يجب الموافقة على الشروط وسياسة الخصوصية","Please accept the terms and privacy policy"),
 ("complete_profile","استكمال البيانات","Complete your profile"),("complete_profile_hint","أكمل اسمك الرباعي ورقم واتساب لإكمال حسابك","Add your four-part name and WhatsApp to finish"),
]: s("auth",k,a,e)
for k,a,e in [
 ("conflict_title","حسابك مرتبط بجهاز آخر","Account linked to another device"),
 ("conflict_body","حسابك مرتبط بجهاز آخر. لاستخدام حسابك على هذا الجهاز، يرجى تقديم طلب تغيير الجهاز","Your account is linked to another device. To use it on this device, please submit a device change request"),
 ("request_btn","طلب تغيير الجهاز","Request device change"),("contact_support","التواصل مع الدعم الفني","Contact support"),
 ("reason_hint","اكتب سبب تغيير الجهاز","Why are you changing device?"),("send","إرسال الطلب","Send request"),
 ("request_sent","تم إرسال طلبك للإدارة، وسيصلك إشعار بعد المراجعة","Your request was sent. You'll be notified after review"),
 ("pending","طلب تغيير الجهاز قيد المراجعة","Device change request under review"),
]: s("device",k,a,e,300)
for k,a,e in [("home","الرئيسية","Home"),("my_courses","دوراتي","My courses"),("certificates","شهاداتي","Certificates"),("account","حسابي","Account")]: s("nav",k,a,e,24)
for k,a,e in [
 ("morning","صباح الخير،","Good morning,"),("evening","مساء الخير،","Good evening,"),("login","تسجيل الدخول","Sign in"),
 ("continue_learning","متابعة التعلم","Continue learning"),("all","الكل","All"),("subscribe","اشترك الآن","Subscribe now"),
 ("subscribed","مشترك","Subscribed"),("continue","متابعة","Continue"),("pending","بانتظار الموافقة","Awaiting approval"),
 ("beneficiaries","مستفيدًا","learners"),("lessons","درسًا","lessons"),("hours","ساعات","hours"),("discount","خصم","OFF"),
 ("farouq_need_sub","فاروق متاح للمشتركين في دورة فعّالة","Farouq is available with an active course"),
 ("choose_course","اختر الدورة","Choose a course"),("empty","لا توجد دورات منشورة حاليًا","No courses yet"),
 ("login_needed","سجّل الدخول لعرض هذا القسم","Sign in to see this section"),
]: s("home",k,a,e)
for k,a,e in [("beginner","مبتدئ","Beginner"),("intermediate","متوسط","Intermediate"),("advanced","متقدم","Advanced")]: s("level",k,a,e,24)
for k,a,e in [
 ("about","نبذة عن الدورة","About this course"),("outcomes","ماذا ستتعلم","What you'll learn"),("curriculum","محاور الدورة","Curriculum"),
 ("instructor","المدرب","Instructor"),("features","مزايا الاشتراك","What's included"),("reviews","آراء المشتركين","Reviews"),
 ("write_review","اكتب رأيك","Write a review"),("no_reviews","لا توجد مراجعات بعد","No reviews yet"),("review_hint","شاركنا تجربتك مع الدورة","Share your experience"),
 ("review_sent","شكرًا! تم نشر رأيك","Thanks! Your review is live"),("admin_reply","رد الإدارة","Reply from SHUELA"),
 ("expired","انتهى الاشتراك","Expired"),("renew","جدّد الاشتراك","Renew"),("lesson_count","درس","lessons"),("minutes","دقيقة","min"),
 ("open_course","الدخول إلى الدورة","Open course"),
]: s("course",k,a,e)
for k,a,e in [
 ("title","الاشتراك في الدورة","Subscribe"),("renew_title","تجديد الاشتراك","Renew subscription"),("coupon","كوبون الخصم","Coupon code"),("apply","تطبيق","Apply"),
 ("coupon_applied","تم تطبيق الكوبون","Coupon applied"),("duration","مدة الاشتراك","Duration"),("days","يومًا","days"),("total","الإجمالي","Total"),
 ("currency","العملة","Currency"),("pay_method","اختر طريقة الدفع","Choose payment method"),("continue","متابعة","Continue"),
 ("transfer_to","حوّل المبلغ إلى الحساب التالي","Transfer the amount to"),("beneficiary","اسم المستفيد","Beneficiary"),("account","رقم الحساب / المحفظة","Account / wallet"),
 ("amount","المبلغ","Amount"),("copy","نسخ","Copy"),("copied","تم النسخ","Copied"),("upload_receipt","تم التحويل، رفع السند","Transferred — upload receipt"),
 ("pick_receipt","اختر صورة السند","Choose receipt photo"),("order_no","رقم الطلب","Order no."),
 ("receipt_done","تم استلام سند الدفع بنجاح. طلبك الآن قيد المراجعة. سيصلك إشعار فور تفعيل اشتراكك","Receipt received. Your order is under review and you'll be notified once it's activated"),
 ("free_activate","تفعيل الاشتراك","Activate"),("activated","تم تفعيل اشتراكك","Your subscription is active"),("no_methods","لا توجد وسائل دفع متاحة لهذه العملة حاليًا","No payment methods for this currency yet"),
 ("reupload_needed","طلبت الإدارة إعادة رفع السند","Please upload the receipt again"),("rejected","تم رفض الطلب","Order rejected"),
]: s("checkout",k,a,e,300)
for k,a,e in [
 ("title","دوراتي","My courses"),("start","البداية","Start"),("end","النهاية","End"),("remaining","متبقي","Left"),("day","يوم","days"),
 ("hour","ساعة","h"),("minute","دقيقة","m"),("empty","لم تشترك في أي دورة بعد","You haven't joined a course yet"),("browse","تصفّح الدورات","Browse courses"),
 ("final_exam","الاختبار النهائي","Final exam"),("exam_locked","أكمل الدروس المطلوبة لفتح الاختبار","Complete the required lessons to unlock the exam"),
 ("start_exam","ابدأ الاختبار","Start exam"),("resume_exam","متابعة الاختبار","Resume exam"),("expired_banner","انتهى اشتراكك في هذه الدورة. تقدمك وشهاداتك محفوظة","Your subscription ended. Your progress and certificates are kept"),
 ("section_lessons","دروس المحور","Section lessons"),("watch","مشاهدة","Watch"),("resume","متابعة","Resume"),("view_result","عرض النتيجة","View result"),
 ("awaiting_result","بانتظار النتيجة","Awaiting result"),
]: s("learn",k,a,e,300)
for k,a,e in [
 ("explain","اشرح لي يا فاروق","Explain this, Farouq"),("save","حفظ","Save"),("saved","محفوظ","Saved"),("download","تنزيل","Download"),
 ("download_unavailable","التنزيل للمشاهدة دون اتصال يتطلب ترخيص Widevine المحمي، وسيتاح بعد تفعيله من الإدارة","Offline viewing needs a protected Widevine licence and will be enabled once configured"),
 ("speed","السرعة","Speed"),("quality","الجودة","Quality"),("auto","تلقائي","Auto"),("lock","قفل الأزرار","Lock controls"),("unlock","اضغط مطولاً لفك القفل","Long-press to unlock"),
 ("next","التالي","Next"),("prev","السابق","Previous"),("autoplay","تشغيل تلقائي","Autoplay"),("attachments","المرفقات","Attachments"),
 ("no_video","لم يُرفع فيديو هذا الدرس بعد","This lesson's video isn't uploaded yet"),("video_error","تعذّر تشغيل الفيديو","Couldn't play the video"),
]: s("player",k,a,e,300)
for k,a,e in [
 ("title","فاروق","Farouq"),("subtitle","مستشارك التعليمي","Your learning advisor"),("typing","يكتب الآن…","typing…"),("input","اكتب رسالتك","Type a message"),
 ("locked_exam","فاروق متوقف مؤقتًا أثناء اختبارك النهائي، ويعود فور التسليم","Farouq is paused during your final exam and returns once you submit"),
 ("locked_expired","انتهى اشتراكك في هذه الدورة. جدّد للعودة إلى محادثتك المحفوظة","Your subscription ended. Renew to return to your saved chat"),
 ("disabled","فاروق غير متاح حاليًا","Farouq is unavailable right now"),("delete_memory","حذف ذاكرة فاروق","Delete Farouq's memory"),
 ("delete_history","حذف سجل الرسائل","Delete message history"),
 ("memory_explain","حذف الذاكرة يمسح ما تعلّمه فاروق عنك في هذه الدورة: مستواك وصعوباتك وأسلوب الشرح المفضل. تبقى رسائلك ظاهرة ما لم تحذف السجل.","Deleting memory erases what Farouq learned about you in this course (level, difficulties, preferred style). Your messages stay unless you delete the history."),
 ("history_explain","حذف السجل يمسح الرسائل من الشاشة ومن الخادم. لا يحذف الذاكرة.","Deleting history removes the messages from your screen and the server. It doesn't erase memory."),
 ("copy","نسخ","Copy"),("pin","تثبيت","Pin"),("unpin","إلغاء التثبيت","Unpin"),("reply","رد","Reply"),("read_aloud","قراءة بصوت","Read aloud"),
 ("back_to_moment","العودة إلى هذه اللحظة","Back to this moment"),("explain_prompt","اشرح لي هذا المقطع","Explain this part"),
 ("limit_reached","وصلت إلى الحد المسموح لهذا اليوم. يمكنك المتابعة غدًا","You've reached today's limit. Continue tomorrow"),
 ("attach","إرفاق","Attach"),("camera","الكاميرا","Camera"),("mic","تسجيل صوتي","Voice"),("memory_deleted","تم حذف الذاكرة","Memory deleted"),("history_deleted","تم حذف السجل","History deleted"),
]: s("farouq",k,a,e,400)
for k,a,e in [
 ("title","الاختبار النهائي","Final exam"),("answered","تمت الإجابة على","Answered"),("of","من","of"),("review","مراجعة الإجابات","Review answers"),
 ("submit","تسليم الاختبار","Submit exam"),("submit_confirm","هل تريد تسليم الاختبار؟ لا يمكن تعديل الإجابات بعد التسليم","Submit the exam? Answers can't be changed after submitting"),
 ("unanswered_warn","بعض الأسئلة بدون إجابة","Some questions are unanswered"),
 ("submitted","تم تسليم اختبارك بنجاح. سيتم إعلامك بالنتيجة فور الانتهاء من تصحيح الاختبار","Your exam was submitted. You'll be notified once grading is complete"),
 ("true","صح","True"),("false","خطأ","False"),("awaiting","بانتظار النتيجة","Awaiting result"),
 ("passed","مبروك! اجتزت الاختبار النهائي","Congratulations! You passed"),("failed","لم تجتز الاختبار هذه المرة","You didn't pass this time"),
 ("retake","إعادة الاختبار","Retake exam"),
 ("retake_confirm","هل تريد إعادة الاختبار؟ يرجى مراجعة إجاباتك جيدًا. هذه محاولتك الأخيرة، وإذا لم تنجح فلن تحصل على شهادة الدورة","Retake the exam? Review your answers carefully. This is your last attempt; if you don't pass you won't receive the certificate"),
 ("final_fail","نعتذر منك، لم تتمكن من اجتياز الاختبار النهائي. شكرًا لاشتراكك معنا","We're sorry, you didn't pass the final exam. Thank you for learning with us"),
 ("your_score","درجتك","Your score"),("frozen","انتهى اشتراكك قبل التسليم. إجاباتك محفوظة وتُستأنف بعد التجديد","Your subscription ended before submitting. Your answers are saved until you renew"),
 ("name_confirm_title","تأكيد اسمك في الشهادة","Confirm your certificate name"),
 ("name_confirm_body","سيُكتب هذا الاسم في شهادتك. راجعه الآن لتجنّب تأخير إصدارها","This name will appear on your certificate. Check it now to avoid delays"),
 ("question","السؤال","Question"),("your_answer","إجابتك","Your answer"),("correct_answer","الإجابة الصحيحة","Correct answer"),("view_certificate","عرض الشهادة","View certificate"),
]: s("exam",k,a,e,400)
for k,a,e in [
 ("title","شهاداتي","My certificates"),("empty","ستظهر شهاداتك هنا بعد اجتياز الاختبار النهائي","Your certificates appear here after you pass a final exam"),
 ("download","تنزيل PDF","Download PDF"),("share","مشاركة","Share"),("whatsapp","واتساب","WhatsApp"),("number","رقم الشهادة","Certificate no."),("issued","تاريخ الإصدار","Issued"),
 ("verified","هذه الشهادة صادرة ومعتمدة من مؤسسة شعلة التعليمية","This certificate is issued and certified by SHUELA Education"),("revoked","ملغاة","Revoked"),
]: s("certs",k,a,e,300)
for k,a,e in [
 ("guest_welcome","أهلاً بك في مؤسسة شعلة التعليمية","Welcome to SHUELA Education"),("language","اللغة","Language"),("dark","الوضع الليلي","Dark mode"),
 ("theme_system","حسب الجهاز","System"),("theme_light","نهاري","Light"),("theme_dark","ليلي","Dark"),("support","الدعم الفني","Support"),
 ("about","عن المؤسسة","About us"),("terms","الشروط والأحكام","Terms"),("privacy","سياسة الخصوصية","Privacy"),("logout","تسجيل الخروج","Sign out"),
 ("logout_confirm","هل تريد تسجيل الخروج؟ يبقى حسابك مرتبطًا بهذا الجهاز","Sign out? Your account stays linked to this device"),
 ("profile","الملف الشخصي","Profile"),("my_subs","اشتراكاتي","My subscriptions"),("settings","الإعدادات","Settings"),("reduce_motion","تقليل الحركة","Reduce motion"),
 ("edit_name","تعديل الاسم","Edit name"),("name_locked","تم إصدار شهادة باسمك. لتصحيح الاسم أرسل طلبًا للإدارة","A certificate was issued with your name. Send a request to correct it"),
 ("name_request","طلب تصحيح الاسم","Request name correction"),("change_photo","تغيير الصورة","Change photo"),("arabic","العربية","العربية"),("english","English","English"),
 ("notifications","الإشعارات","Notifications"),("email_label","البريد","Email"),("whatsapp_label","واتساب","WhatsApp"),("id_label","رقم الطالب","Student ID"),
 ("active_until","فعّال حتى","Active until"),("sounds","الأصوات","Sounds"),
]: s("account",k,a,e,300)
for k,a,e in [("title","الإشعارات","Notifications"),("empty","لا توجد إشعارات","No notifications"),("mark_all","تعليم الكل كمقروء","Mark all read")]: s("notifications",k,a,e)
for k,a,e in [
 ("title","الدعم الفني","Support"),("input","اكتب رسالتك للدعم","Message support"),("empty","مرحبًا! كيف يمكننا مساعدتك؟","Hi! How can we help?"),
 ("guest_name","الاسم","Name"),("guest_contact","واتساب أو بريد للتواصل","WhatsApp or email"),("start","بدء المحادثة","Start chat"),("whatsapp","واتساب الدعم","Support WhatsApp"),
]: s("support",k,a,e)
for k,a,e in [
 ("retry","إعادة المحاولة","Retry"),("error","حدث خطأ غير متوقع","Something went wrong"),("offline","لا يوجد اتصال بالإنترنت","You're offline"),
 ("offline_cached","تعرض آخر نسخة محفوظة","Showing saved data"),("cancel","إلغاء","Cancel"),("confirm","تأكيد","Confirm"),("back","رجوع","Back"),
 ("save","حفظ","Save"),("close","إغلاق","Close"),("ok","حسنًا","OK"),("send","إرسال","Send"),("done","تم","Done"),("delete","حذف","Delete"),
 ("maintenance","التطبيق في صيانة قصيرة، نعود قريبًا","We're under short maintenance"),("update_required","يتوفر تحديث مطلوب للتطبيق","An app update is required"),
 ("see_all","عرض الكل","See all"),("currency_YER","ر.ي","YER"),("currency_SAR","ر.س","SAR"),("currency_USD","$","USD"),
]: s("common",k,a,e,300)

ACTIONS = ["none","open_course","open_category","open_my_courses","open_certificates","open_account","open_support","open_farouq","open_notifications","open_page","open_login","continue_learning"]
E = []
def el(id, screen, type, ar, en, **kw): E.append({"id":id,"screen":screen,"type":type,"label":{"ar":ar,"en":en},"minAppVersion":1,**kw})
el("home.header","home","section","رأس الصفحة","Header",canHide=False)
el("home.banners","home","section","البانرات","Banners",canHide=True,editor="banners")
el("home.categories","home","section","التصنيفات","Categories",canHide=True,editor="categories")
el("home.courses","home","section","بطاقات الدورات","Course cards",canHide=False,editor="courses")
el("home.farouq","home","section","بطاقة فاروق","Farouq card",canHide=True,editor="farouq")
el("home.continue","home","widget","متابعة التعلم بالرأس","Continue-learning pill",canHide=True)
el("home.notifications_btn","home","button","زر الإشعارات","Notifications button",canHide=True,action="open_notifications")
el("account.support","account","button","الدعم الفني","Support",canHide=False,action="open_support")
el("account.about","account","button","عن المؤسسة","About",canHide=True,action="open_page",target="about")
el("account.terms","account","button","الشروط","Terms",canHide=False,action="open_page",target="terms")
el("account.privacy","account","button","الخصوصية","Privacy",canHide=False,action="open_page",target="privacy")
el("course.reviews","course","section","المراجعات","Reviews",canHide=True)
el("course.features","course","section","المزايا","Features",canHide=True)
el("course.outcomes","course","section","المخرجات","Outcomes",canHide=True)
el("player.explain_btn","player","button","اشرح لي يا فاروق","Explain button",canHide=True,action="open_farouq")
el("player.save_btn","player","button","حفظ الدرس","Save lesson",canHide=True)
el("player.download_btn","player","button","تنزيل","Download",canHide=True)
el("player.farouq_fab","player","widget","زر فاروق العائم","Farouq floating button",canHide=True)

SCREENS = [
 ("splash","الافتتاحية","Splash",["texts","theme.splash timings","sound"],[]),
 ("auth","الدخول والتسجيل والاستعادة","Sign-in, sign-up, recovery",["texts","google toggle (integrations)"],["field order is fixed by the spec"]),
 ("device","تغيير الجهاز","Device change",["texts"],["binding rule is a server security rule, not a visual setting"]),
 ("home","الرئيسية","Home",["texts","sections order/visibility","banners","categories","cards","continue timing","theme"],[]),
 ("course","تفاصيل الدورة","Course details",["texts","sections visibility","→ course editor (price, content)"],[]),
 ("checkout","الدفع والسند","Checkout & receipt",["texts","→ payment methods","→ coupons","→ prices"],["price is always computed by the server"]),
 ("learn","دوراتي والدروس","My courses & lessons",["texts","→ rules.completion","→ rules.subscription"],["watch % is never shown to students (spec)"]),
 ("player","المشغل","Player",["texts","buttons visibility","→ lesson editor"],["FLAG_SECURE + watermark cannot be disabled remotely"]),
 ("farouq","فاروق","Farouq",["texts","→ Farouq settings (photo, persona, limits)"],["isolation & exam lock are server rules"]),
 ("exam","الاختبار والنتائج","Exam & results",["texts","→ rules.exam","→ question bank"],["result timing can't be bypassed from the editor"]),
 ("certs","الشهادات","Certificates",["texts","→ certificate template editor"],[]),
 ("account","حسابي والإعدادات","Account & settings",["texts","buttons","→ policies"],[]),
 ("notifications","الإشعارات","Notifications",["texts","→ notification centre"],[]),
 ("support","الدعم الفني","Support",["texts","→ support inbox","contact info"],[]),
 ("common","عام وصيانة","Common & maintenance",["texts","maintenance","min version"],[]),
]
RULES = {
 "subscription.defaultDays": {"type":"int","default":30,"min":1,"max":3650,"ar":"مدة الاشتراك الافتراضية (يوم)","en":"Default subscription days"},
 "subscription.remindHours": {"type":"intList","default":[72,24],"min":1,"max":720,"ar":"تذكير قبل الانتهاء (ساعات)","en":"Reminders before expiry (hours)"},
 "completion.thresholdPct": {"type":"int","default":80,"min":50,"max":100,"ar":"نسبة إكمال الفيديو لفتح الاختبار","en":"Video completion % for exam"},
 "exam.tfCount": {"type":"int","default":10,"min":0,"max":50,"ar":"عدد أسئلة صح/خطأ","en":"True/false questions"},
 "exam.mcqCount": {"type":"int","default":15,"min":0,"max":50,"ar":"عدد أسئلة الاختيار","en":"Multiple-choice questions"},
 "exam.passPct": {"type":"int","default":70,"min":1,"max":100,"ar":"حد النجاح %","en":"Pass mark %"},
 "exam.attempts": {"type":"int","default":2,"min":1,"max":5,"ar":"عدد المحاولات","en":"Attempts"},
 "exam.resultDelayHours": {"type":"int","default":24,"min":0,"max":168,"ar":"تأخير إظهار النتيجة (ساعات)","en":"Result delay (hours)"},
 "farouq.dailyMessages": {"type":"int","default":60,"min":0,"max":1000,"ar":"حد رسائل فاروق اليومي لكل طالب","en":"Farouq daily messages per student"},
 "farouq.maxChars": {"type":"int","default":2000,"min":100,"max":8000,"ar":"أقصى طول للرسالة","en":"Max message length"},
 "farouq.monthlyBudgetUsd": {"type":"int","default":50,"min":0,"max":100000,"ar":"ميزانية فاروق الشهرية ($)","en":"Farouq monthly budget ($)"},
 "beneficiaries.refreshMinutes": {"type":"int","default":60,"min":5,"max":1440,"ar":"فاصل تحديث عدد المستفيدين (دقائق)","en":"Learner count refresh (minutes)"},
}
THEME = {
 "light.background":"#F1F2F6","light.primary":"#A00102","light.text":"#000000","light.card":"#FFFFFFB8",
 "dark.background":"#000000","dark.primary":"#A00102","dark.text":"#F4F4F6","dark.card":"#16161ACC",
 "success":"#1E8E4E","radius":18,"cardBorderOpacity":0.08,"shadowOpacity":0.06,"fontFamily":"Almarai",
 "ambient.enabled":True,"ambient.intensity":1.0,"ambient.speed":1.0,"motion.pageMs":420,"splash.firstMs":2000,"splash.welcomeMs":1800,"splash.laterMs":2000,
 "home.flameSwapFirstMs":4000,"home.flameSwapEveryMs":7000,
}
doc = {"schemaVersion":1,"texts":T,"elements":E,"actions":ACTIONS,"screens":[{"id":a,"ar":b,"en":c,"editable":d,"exceptions":e} for a,b,c,d,e in SCREENS],"rules":RULES,"theme":THEME,"fonts":["Almarai","IBMPlexSansArabic"]}
json.dump(doc, open(__file__.replace("gen_catalog.py","ui_catalog.json"),"w"), ensure_ascii=False, indent=1)
print(len(T),"texts",len(E),"elements")
