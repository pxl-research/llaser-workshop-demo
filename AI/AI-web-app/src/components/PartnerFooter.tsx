import pxlSmartIctLogo from "../assets/logos/pxl-smart-ict.png";
import kuLeuvenDistrinetLogo from "../assets/logos/ku-leuven-distrinet.png";
import vlaioLogo from "../assets/logos/vlaio.png";
import "../styles/partner-footer.css";

// The project partners and the funder, shown at the bottom of every page.
export function PartnerFooter() {
  return (
    <footer className="partner-footer">
      <div className="partner-footer__inner">
        <div className="partner-footer__group">
          <span className="partner-footer__label">A research project by</span>
          <img className="partner-footer__logo" src={pxlSmartIctLogo} alt="PXL Smart ICT" />
          <img
            className="partner-footer__logo partner-footer__logo--stacked"
            src={kuLeuvenDistrinetLogo}
            alt="KU Leuven DistriNet"
          />
        </div>
        <div className="partner-footer__group">
          <span className="partner-footer__label">Supported by</span>
          <img className="partner-footer__logo" src={vlaioLogo} alt="VLAIO" />
        </div>
      </div>
    </footer>
  );
}
