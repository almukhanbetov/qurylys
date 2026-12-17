import { getMeOrNull } from "@/lib/session";
import { getI18n } from "@/lib/i18n/server";
import { Icon } from "@/components/ui/Icon";
import { Logo } from "./Logo";
import { SearchForm } from "./SearchForm";
import { LanguageSwitcher } from "./LanguageSwitcher";
import { MainNav, MobileMenu } from "./MainNav";
import { HeaderAccount } from "./AccountActions";

export async function Header() {
  const { t } = await getI18n();
  const signedIn = (await getMeOrNull()) !== null;

  return (
    <header className="sticky top-0 z-30 bg-brand-900 text-white">
      <div className="mx-auto flex max-w-[1600px] flex-wrap items-center gap-x-3 gap-y-2 px-4 py-2.5 sm:px-6 md:flex-nowrap md:gap-6">
        <Logo suffix={t.header.logoSuffix} />

        {/* Choosing a city arrives with the city filter of the catalogue: visibly disabled, not fake. */}
        <span
          aria-disabled="true"
          title={`${t.header.cityHint} — ${t.common.stageNotice}`}
          className="hidden shrink-0 cursor-not-allowed items-center gap-1.5 text-sm text-brand-200 xl:flex"
        >
          <Icon name="pin" className="h-4 w-4" />
          {t.header.city}
        </span>

        <div className="order-last w-full md:order-none md:flex-1">
          <SearchForm />
        </div>

        <div className="ml-auto flex items-center gap-2">
          {/* The cart arrives in a later stage: visibly disabled, not fake. */}
          <span
            aria-disabled="true"
            title={`${t.header.cart} — ${t.common.stageNotice}`}
            className="hidden h-11 w-11 cursor-not-allowed place-items-center rounded-xl text-brand-300 sm:grid"
          >
            <Icon name="cart" className="h-6 w-6" />
            <span className="sr-only">
              {t.header.cart} — {t.common.stageNotice}
            </span>
          </span>
          <HeaderAccount signedIn={signedIn} />
          <LanguageSwitcher />
          <MobileMenu signedIn={signedIn} />
        </div>
      </div>
      <MainNav />
    </header>
  );
}
