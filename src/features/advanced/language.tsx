import { createContext, useContext, useEffect, useState, type PropsWithChildren } from 'react';
import { supabase } from '@/lib/supabase';

export type Language = 'en' | 'te' | 'hi';

const words = {
  overview: ['Overview', 'అవలోకనం', 'अवलोकन'],
  profile: ['Profile', 'ప్రొఫైల్', 'प्रोफ़ाइल'],
  addresses: ['Addresses', 'చిరునామాలు', 'पते'],
  orders: ['Orders', 'ఆర్డర్లు', 'ऑर्डर'],
  reviews: ['Reviews', 'సమీక్షలు', 'समीक्षाएँ'],
  loyalty: ['Loyalty points', 'లాయల్టీ పాయింట్లు', 'लॉयल्टी अंक'],
  support: ['Support', 'సహాయం', 'सहायता'],
  home: ['Home', 'హోమ్', 'होम'],
  shop: ['All groceries', 'అన్ని కిరాణా సరుకులు', 'सभी किराना सामान'],
  deals: ['Deals', 'ఆఫర్లు', 'ऑफ़र'],
  account: ['Account', 'ఖాతా', 'खाता'],
  signin: ['Sign in', 'లాగిన్', 'साइन इन'],
  cart: ['Cart', 'కార్ట్', 'कार्ट'],
  wishlist: ['Wishlist', 'ఇష్టమైనవి', 'पसंदीदा'],
  search: ['Search groceries', 'కిరాణా సరుకుల కోసం వెతకండి', 'किराना खोजें'],
  assistant: ['Shopping assistant', 'షాపింగ్ సహాయకుడు', 'खरीदारी सहायक'],
  lists: ['Saved lists', 'సేవ్ చేసిన జాబితాలు', 'सहेजी गई सूचियाँ'],
  referral: ['Referrals', 'రిఫరల్స్', 'रेफ़रल'],
  notifications: ['Notifications', 'నోటిఫికేషన్లు', 'सूचनाएँ'],
  language: ['Language', 'భాష', 'भाषा'],
  find: ['Find products', 'సరుకులు వెతకండి', 'उत्पाद खोजें'],
  add: ['Add selected to cart', 'ఎంచుకున్నవి కార్ట్‌లో చేర్చండి', 'चुने हुए सामान कार्ट में जोड़ें'],
  save: ['Save list', 'జాబితాను సేవ్ చేయండి', 'सूची सहेजें'],
  budget: ['Item budget (₹)', 'సరుకుల బడ్జెట్ (₹)', 'सामान का बजट (₹)'],
  loading: ['Loading…', 'లోడ్ అవుతోంది…', 'लोड हो रहा है…'],
  add_to_cart: ['Add to cart', 'కార్ట్‌లో చేర్చు', 'कार्ट में जोड़ें'],
  out_of_stock: ['Out of stock', 'స్టాక్ లేదు', 'स्टॉक में नहीं'],
  in_stock: ['In stock', 'అందుబాటులో ఉంది', 'स्टॉक में उपलब्ध'],
  checkout: ['Proceed to checkout', 'చెక్అవుట్‌కు వెళ్లండి', 'चेकआउट पर जाएँ'],
  place_cod: ['Place COD order', 'క్యాష్ ఆన్ డెలివరీ ఆర్డర్ చేయండి', 'कैश ऑन डिलीवरी ऑर्डर करें'],
  create_order: ['Create order and continue', 'ఆర్డర్ సృష్టించి కొనసాగండి', 'ऑर्डर बनाएँ और आगे बढ़ें'],
  redeem_points: ['Redeem points', 'పాయింట్లను రీడీమ్ చేయండి', 'अंक भुनाएँ'],
  generate_invoice: ['Generate GST invoice', 'GST ఇన్వాయిస్ రూపొందించండి', 'GST चालान बनाएँ'],
  sign_out: ['Sign out', 'సైన్ అవుట్', 'साइन आउट'],
  cancel_order: ['Cancel order', 'ఆర్డర్ రద్దు చేయండి', 'ऑर्डर रद्द करें'],
  request_return: ['Request return', 'రిటర్న్ అభ్యర్థించండి', 'रिटर्न का अनुरोध करें'],
  register_cta: ['Create customer account', 'కస్టమర్ ఖాతా తెరవండి', 'ग्राहक खाता बनाएँ'],
  forgot_cta: ['Forgot password?', 'పాస్‌వర్డ్ మర్చిపోయారా?', 'पासवर्ड भूल गए?'],
  invalid_email: ['Enter a valid email.', 'సరైన ఇమెయిల్ నమోదు చేయండి.', 'मान्य ईमेल दर्ज करें।'],
  invalid_password: ['Use 12–128 characters.', '12–128 అక్షరాలను ఉపయోగించండి.', '12–128 अक्षर उपयोग करें।'],
} as const;

export type Word = keyof typeof words;

const Context = createContext<{
  language: Language;
  setLanguage: (l: Language) => void;
  t: (k: Word) => string;
}>({
  language: 'en',
  setLanguage: () => {},
  t: (k) => words[k][0],
});

export function LanguageProvider({ children }: PropsWithChildren) {
  const [language, setLanguageState] = useState<Language>(() => {
    try {
      const v = localStorage.getItem('smartmart-language');
      return v === 'te' || v === 'hi' ? v : 'en';
    } catch {
      /* storage unavailable */
      return 'en';
    }
  });

  useEffect(() => {
    document.documentElement.lang = language;
    try {
      localStorage.setItem('smartmart-language', language);
    } catch {
      /* storage unavailable */
    }
  }, [language]);

  function setLanguage(next: Language) {
    setLanguageState(next);
    if (supabase) {
      void supabase.auth.getUser().then(({ data }) => {
        if (data.user) {
          void supabase!.from('profiles').update({ preferred_language: next }).eq('id', data.user.id);
        }
      });
    }
  }

  return (
    <Context.Provider
      value={{
        language,
        setLanguage,
        t: (k) => words[k][language === 'te' ? 1 : language === 'hi' ? 2 : 0],
      }}
    >
      {children}
    </Context.Provider>
  );
}

export const useLanguage = () => useContext(Context);

export function LanguageSelect() {
  const { language, setLanguage, t } = useLanguage();
  return (
    <select
      aria-label={t('language')}
      className="border rounded-lg p-2 text-xs bg-white"
      value={language}
      onChange={(e) => setLanguage(e.target.value as Language)}
    >
      <option value="en">English</option>
      <option value="te">తెలుగు</option>
      <option value="hi">हिन्दी</option>
    </select>
  );
}
