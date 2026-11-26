//+------------------------------------------------------------------+
//|  GaboRiskMT5.mq5  v0.1                                           |
//|  Panel de riesgo fijo en USD para MT5 (gabomondo)                |
//|  - SL arrastrable: el lotaje se calcula solo para el riesgo $    |
//|  - TP por Profit $ (arrastrable), BE, trailing, limite diario    |
//+------------------------------------------------------------------+
#property copyright "gabomondo"
#property link      "https://gabomondo.com"
#property version   "1.30"
#property description "GaboRisk MT5 - riesgo fijo en USD, SL arrastrable con lote automatico"

#include <Trade\Trade.mqh>

//--- inputs
enum ENUM_RISK_BASE
{
   RB_BALANCE = 0, // Balance
   RB_EQUITY  = 1  // Equity
};

#define PNL_W  320
#define NLINES 24

input long   InpMagic       = 20261118; // Magic
input int    InpDeviation   = 30;       // Slippage maximo (puntos)
input double InpDefRisk     = 100.0;    // Riesgo $ inicial
input double InpDefRiskPct  = 1.0;      // Riesgo % inicial
input ENUM_RISK_BASE InpRiskBase = RB_BALANCE; // Base del riesgo en %
input double InpDefProfit   = 200.0;    // Profit $ inicial
input double InpDefCushion  = 10.0;     // Colchon BE $ inicial
input double InpDefTrailPct = 25.0;     // Trail persigue % del Profit inicial
input double InpInitSlPct   = 0.15;     // Distancia inicial del SL (% del precio)
input int    InpDayResetHour = 0;       // Hora de corte del dia (hora del servidor, 0-23)
input double InpMaxSpread   = 0;        // Spread maximo para entrar (puntos, 0 = sin filtro)
input double InpCommPerLot  = 0;        // Comision ida y vuelta por lote en USD (0 = no contarla)
input bool   InpLogCsv      = true;     // Guardar registro CSV de operaciones
input int    InpPanelX      = 10;       // Panel X
input int    InpPanelY      = 20;       // Panel Y
input color  InpZoneLoss    = C'96,32,36';  // Color zona roja
input color  InpZoneGain    = C'28,86,52';  // Color zona verde

//--- estado
CTrade trade;
double g_tick = 0, g_stepLot = 0.01, g_minLot = 0.01, g_maxLot = 100;
double g_risk = 100, g_profit = 200, g_lots = 0.10, g_cushion = 10, g_be = 0, g_trailPct = 25;
double g_maxLots = 0, g_limP = 0, g_limL = 0;
bool   g_auto = true, g_trail = false;
double g_riskPct = 1.0;
double g_trailStart = 0;
bool   g_planCapped = false;
bool   g_trailAutoDone = false;
bool   g_riskIsPct = false;
int    g_infoY = 380, g_panelH = 462, g_tn = 0;
string g_tl[NLINES];
color  g_tc[NLINES];
ulong  g_ticket = 0;
bool   g_beDone = false;
int    g_posCount = 0;
double g_bVol = 0, g_bAvg = 0, g_bProfit = 0, g_bSL = 0, g_bTP = 0;
bool   g_bLong = true, g_bMixed = false, g_bSlDiff = false;
datetime g_bTime = 0;
string g_sig = "", g_rbSig = "";
int    g_rbTries = 0;
double g_slSet = 0, g_tpSet = 0, g_slSeen = 0, g_tpSeen = 0;
int    g_slStable = 0, g_tpStable = 0;
bool   g_hadPos = false;
bool   g_cfgOpen = false;
int    g_infoSz = 8;
int    g_cfgBase = 0, g_cfgH = 0;
datetime g_warnLDay = 0, g_warnGDay = 0;
double g_logMaxVol = 0;
string g_logSide = "";
datetime g_logStart = 0;
string g_cfgObj[19] = {"GR_l_cush","GR_l_be","GR_l_tstart","GR_l_trail","GR_l_maxl","GR_l_limp","GR_l_liml",
                       "GR_ed_cush","GR_ed_be","GR_ed_tstart","GR_ed_trail","GR_ed_maxl","GR_ed_limp","GR_ed_liml",
                       "GR_l_rst","GR_ed_rst","GR_btn_reset","GR_l_font","GR_btn_font"};
bool   g_cleanPend = false;
int    g_cleanTries = 0;
ulong  g_cleanMs = 0;
ulong  g_lastModMs = 0, g_lastCloseMs = 0, g_alertMs = 0;
string g_alert = "";
int    g_planSide = 0;
double g_planLots = 0, g_planRisk = 0, g_dayPnl = 0;
int    g_px = 10, g_py = 20, g_dx = 0, g_dy = 0;
bool   g_drag = false, g_wasDown = false;

//+------------------------------------------------------------------+
//| utilidades                                                       |
//+------------------------------------------------------------------+
string GVKey(const string n) { return "GR_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + n; }
double GVGet(const string n, const double def) { string k = GVKey(n); return GlobalVariableCheck(k) ? GlobalVariableGet(k) : def; }
void   GVSet(const string n, const double v) { GlobalVariableSet(GVKey(n), v); }

double ParseNum(string s)
{
   StringReplace(s, ",", ".");
   StringTrimLeft(s);
   StringTrimRight(s);
   return StringToDouble(s);
}

double RiskBase() { return (InpRiskBase == RB_EQUITY) ? AccountInfoDouble(ACCOUNT_EQUITY) : AccountInfoDouble(ACCOUNT_BALANCE); }
double RiskUsd()  { return g_riskIsPct ? RiskBase() * g_riskPct / 100.0 : g_risk; }

string Usd(const double v) { return (v >= 0 ? "+" : "-") + "$" + DoubleToString(MathAbs(v), 2); }

int LotDigits();

double CommUsd(const double lots) { return (InpCommPerLot > 0 ? InpCommPerLot * lots : 0.0); }

double SpreadPts()
{
   double a = SymbolInfoDouble(_Symbol, SYMBOL_ASK), b = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(a <= 0 || b <= 0 || _Point <= 0) return 0;
   return (a - b) / _Point;
}

string RRtxt(const double profit, const double risk)
{
   if(profit > 0 && risk > 0) return "  |  R:R 1:" + DoubleToString(profit / risk, 2);
   return "";
}

// Registro CSV (carpeta comun de MetaTrader: Archivo > Abrir carpeta comun > Files)
void WriteLog(const string ev, const string side, const double lots, const double price,
              const double sl, const double tp, const double pnl, const string note)
{
   if(!InpLogCsv) return;
   string login = IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN));
   string fn = "GaboRisk_" + login + ".csv";
   int h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE, ';');
   if(h == INVALID_HANDLE) { Print("GaboRisk: no pude abrir el registro ", fn, " (error ", GetLastError(), ")"); return; }
   if(FileSize(h) == 0)
      FileWrite(h, "hora_servidor", "cuenta", "simbolo", "evento", "lado", "lotes", "precio", "sl", "tp",
                "riesgo_usd", "profit_usd", "resultado_usd", "detalle");
   FileSeek(h, 0, SEEK_END);
   FileWrite(h, TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS), login, _Symbol, ev, side,
             DoubleToString(lots, LotDigits()), DoubleToString(price, _Digits),
             DoubleToString(sl, _Digits), DoubleToString(tp, _Digits),
             DoubleToString(RiskUsd(), 2), DoubleToString(g_profit, 2),
             (pnl == EMPTY_VALUE ? "" : DoubleToString(pnl, 2)), note);
   FileClose(h);
}

void LogClose()
{
   if(!InpLogCsv || g_logStart == 0) return;
   double pnl = 0;
   string why = "";
   if(HistorySelect(g_logStart - 1, TimeTradeServer() + 60))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
         long ty = HistoryDealGetInteger(tk, DEAL_TYPE);
         if(ty != DEAL_TYPE_BUY && ty != DEAL_TYPE_SELL) continue;
         pnl += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
              + HistoryDealGetDouble(tk, DEAL_SWAP)   + HistoryDealGetDouble(tk, DEAL_FEE);
         long en = HistoryDealGetInteger(tk, DEAL_ENTRY);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            long rs = HistoryDealGetInteger(tk, DEAL_REASON);
            if(rs == DEAL_REASON_SL) why = "SL";
            else if(rs == DEAL_REASON_TP) why = "TP";
            else if(rs == DEAL_REASON_EXPERT) why = "EA";
            else if(rs == DEAL_REASON_CLIENT || rs == DEAL_REASON_MOBILE || rs == DEAL_REASON_WEB) why = "Manual";
            else why = "Otro";
         }
      }
   }
   WriteLog("CIERRE", g_logSide, g_logMaxVol, 0, 0, 0, pnl, why);
   g_logStart = 0;
   g_logMaxVol = 0;
}

double Snap(const double p)
{
   double t = (g_tick > 0 ? g_tick : _Point);
   return NormalizeDouble(MathRound(p / t) * t, _Digits);
}

int LotDigits()
{
   int d = 0;
   double s = g_stepLot;
   while(d < 8 && MathAbs(s - MathRound(s)) > 1e-9) { s *= 10.0; d++; }
   return d;
}

double FloorLots(const double raw)
{
   double l = MathFloor(raw / g_stepLot + 1e-9) * g_stepLot;
   return NormalizeDouble(l, LotDigits());
}

double CeilLots(const double raw)
{
   double l = MathCeil(raw / g_stepLot - 1e-9) * g_stepLot;
   return NormalizeDouble(l, LotDigits());
}

// Tope efectivo de lotes: el menor entre el Max. lotes del panel y el maximo del simbolo
double EffMaxLots()
{
   double m = g_maxLot;
   if(g_maxLots > 0) m = MathMin(m, g_maxLots);
   return m;
}

double StopsMin()
{
   double lvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double frz = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   return MathMax(MathMax(lvl, frz), 4.0 * g_tick);
}

void SetAlert(const string t) { g_alert = t; g_alertMs = GetTickCount64(); }

void SetText(const string n, const string t) { ObjectSetString(0, n, OBJPROP_TEXT, (t == "" ? " " : t)); }

int InfoLineH() { return g_infoSz * 2; }

//+------------------------------------------------------------------+
//| calculo de riesgo (usa OrderCalcProfit: exacto en moneda cuenta) |
//+------------------------------------------------------------------+
// USD por unidad de precio para 'lots' lotes
double UsdPerUnit(const bool isLong, const double lots)
{
   if(lots <= 0) return 0;
   double p  = isLong ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double mv = g_tick * 100.0;
   double pr = 0;
   bool ok = isLong ? OrderCalcProfit(ORDER_TYPE_BUY,  _Symbol, lots, p, p + mv, pr)
                    : OrderCalcProfit(ORDER_TYPE_SELL, _Symbol, lots, p, p - mv, pr);
   if(!ok || pr <= 0) return 0;
   return pr / mv;
}

// Lotes para que, si toca el SL, la perdida sea <= riskUsd. Redondea hacia abajo.
double LotsForRisk(const bool isLong, const double slPrice, const double riskUsd, double &realRisk)
{
   realRisk = 0;
   double entry = isLong ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pr = 0;
   ENUM_ORDER_TYPE t = isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!OrderCalcProfit(t, _Symbol, 1.0, entry, slPrice, pr)) return 0;
   double lossPerLot = -pr;
   if(lossPerLot <= 0 || riskUsd <= 0) return 0;
   lossPerLot += InpCommPerLot;
   double lots = FloorLots(riskUsd / lossPerLot);
   if(lots < g_minLot) return 0;
   double em = FloorLots(EffMaxLots());
   if(lots > em) lots = em;
   if(lots < g_minLot) return 0;
   realRisk = lots * lossPerLot;
   return lots;
}

//+------------------------------------------------------------------+
//| posiciones                                                       |
//+------------------------------------------------------------------+
bool SelectFirstPos()
{
   g_posCount = 0; g_bVol = 0; g_bProfit = 0; g_bSL = 0; g_bTP = 0; g_bAvg = 0; g_bTime = 0;
   g_bMixed = false; g_bSlDiff = false;
   double sumPV = 0;
   int nL = 0, nS = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      string sy = PositionGetSymbol(i);
      if(sy != _Symbol) continue;
      g_posCount++;
      double psl = PositionGetDouble(POSITION_SL), ptp = PositionGetDouble(POSITION_TP);
      datetime pt = (datetime)PositionGetInteger(POSITION_TIME);
      if(g_posCount == 1)
      {
         g_ticket = (ulong)PositionGetInteger(POSITION_TICKET);
         g_bSL = psl; g_bTP = ptp; g_bTime = pt;
      }
      else
      {
         if(MathAbs(psl - g_bSL) > g_tick * 0.5 || MathAbs(ptp - g_bTP) > g_tick * 0.5) g_bSlDiff = true;
         if(pt < g_bTime) g_bTime = pt;
      }
      double v = PositionGetDouble(POSITION_VOLUME);
      g_bVol += v;
      sumPV += v * PositionGetDouble(POSITION_PRICE_OPEN);
      g_bProfit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) nL++; else nS++;
   }
   if(g_posCount == 0) return false;
   g_bAvg = sumPV / g_bVol;
   g_bLong = (nL > 0);
   g_bMixed = (nL > 0 && nS > 0);
   return PositionSelectByTicket(g_ticket);
}

void CloseAllPositions(const bool onlySymbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(onlySymbol && PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      trade.PositionClose(t);
   }
}

void DeleteAllPendings(const bool onlySymbol)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(onlySymbol && OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      trade.OrderDelete(t);
   }
}

int CountPendings(const bool onlySymbol)
{
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(onlySymbol && OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      n++;
   }
   return n;
}

// Al quedar sin posiciones (SL, TP, BE o cierre manual) borra las pendientes del simbolo
void CleanPendingsAfterFlat()
{
   if(!g_cleanPend) return;
   if(CountPendings(true) == 0) { g_cleanPend = false; return; }
   if(GetTickCount64() - g_cleanMs < 400) return;
   g_cleanMs = GetTickCount64();
   int n = CountPendings(true);
   DeleteAllPendings(true);
   g_cleanTries++;
   if(CountPendings(true) == 0)
   {
      g_cleanPend = false;
      SetAlert("Posicion cerrada: " + IntegerToString(n) + " pendiente(s) cancelada(s)");
   }
   else if(g_cleanTries >= 8)
   {
      g_cleanPend = false;
      SetAlert("No pude cancelar todas las pendientes: revisalas a mano");
   }
}

bool ModifyPos(const double sl, const double tp)
{
   if(GetTickCount64() - g_lastModMs < 300) return false;
   g_lastModMs = GetTickCount64();
   bool all = true;
   string err = "";
   double h = g_tick * 0.5;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      string sy = PositionGetSymbol(i);
      if(sy != _Symbol) continue;
      ulong tk = (ulong)PositionGetInteger(POSITION_TICKET);
      double csl = PositionGetDouble(POSITION_SL), ctp = PositionGetDouble(POSITION_TP);
      if(MathAbs(csl - sl) <= h && MathAbs(ctp - tp) <= h) continue;
      if(!trade.PositionModify(tk, sl, tp))
      {
         all = false;
         err = trade.ResultRetcodeDescription() + " (" + IntegerToString((int)trade.ResultRetcode()) + ")";
         Print("GaboRisk Modify fallo #", tk, ": ", err, " | sl=", DoubleToString(sl, _Digits), " tp=", DoubleToString(tp, _Digits),
               " bid=", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), _Digits), " ask=", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits),
               " stops=", SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), " freeze=", SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
      }
   }
   if(!all) SetAlert("Modify rechazado: " + err);
   return all;
}

//+------------------------------------------------------------------+
//| dia / limites                                                    |
//+------------------------------------------------------------------+
datetime DayStart()
{
   datetime now = TimeTradeServer();
   MqlDateTime d;
   TimeToStruct(now, d);
   d.hour = (int)MathMax(0, MathMin(23, InpDayResetHour)); d.min = 0; d.sec = 0;
   datetime st = StructToTime(d);
   if(st > now) st -= 86400;
   return st;
}

bool IsLocked()
{
   string k = GVKey("lock");
   return GlobalVariableCheck(k) && (datetime)(long)GlobalVariableGet(k) == DayStart();
}

double DayPnlRaw()
{
   double sum = 0;
   if(HistorySelect(DayStart(), TimeTradeServer() + 60))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         long ty = HistoryDealGetInteger(tk, DEAL_TYPE);
         if(ty != DEAL_TYPE_BUY && ty != DEAL_TYPE_SELL) continue;
         sum += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
              + HistoryDealGetDouble(tk, DEAL_SWAP)   + HistoryDealGetDouble(tk, DEAL_FEE);
      }
   }
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      sum += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return sum;
}

double DayResult()
{
   double pnl = DayPnlRaw();
   string kd = GVKey("base_day");
   if(GlobalVariableCheck(kd) && (datetime)(long)GlobalVariableGet(kd) == DayStart())
      pnl -= GVGet("base", 0);
   return pnl;
}

void LockDay(const string why)
{
   GVSet("lock", (double)DayStart());
   CloseAllPositions(false);
   DeleteAllPendings(false);
   SetAlert("DIA BLOQUEADO: " + why);
}

void CheckDay()
{
   g_dayPnl = DayResult();
   if(IsLocked())
   {
      if((PositionsTotal() > 0 || OrdersTotal() > 0) && GetTickCount64() - g_lastCloseMs > 1000)
      {
         g_lastCloseMs = GetTickCount64();
         CloseAllPositions(false);
         DeleteAllPendings(false);
      }
      return;
   }
   if(g_limP > 0 && g_dayPnl >= g_limP)       LockDay("ganancia maxima alcanzada");
   else if(g_limL > 0 && g_dayPnl <= -g_limL) LockDay("perdida maxima alcanzada");
   else
   {
      datetime ds = DayStart();
      if(g_limL > 0 && g_dayPnl <= -0.8 * g_limL && g_warnLDay != ds)
      {
         g_warnLDay = ds;
         SetAlert("Cerca del limite de perdida: " + Usd(g_dayPnl) + " de -$" + DoubleToString(g_limL, 0) + " (80%)");
         PlaySound("alert.wav");
      }
      if(g_limP > 0 && g_dayPnl >= 0.8 * g_limP && g_warnGDay != ds)
      {
         g_warnGDay = ds;
         SetAlert("Cerca del limite de ganancia: " + Usd(g_dayPnl) + " de +$" + DoubleToString(g_limP, 0) + " (80%)");
         PlaySound("alert.wav");
      }
   }
}

bool DayNear()
{
   return (g_limL > 0 && g_dayPnl <= -0.8 * g_limL) || (g_limP > 0 && g_dayPnl >= 0.8 * g_limP);
}

void ResetDay()
{
   string w = ObjectGetString(0, "GR_ed_rst", OBJPROP_TEXT);
   StringTrimLeft(w);
   StringTrimRight(w);
   StringToUpper(w);
   if(w != "REINICIAR") { SetAlert("Para reiniciar el dia escribi REINICIAR en el cuadro de al lado"); return; }
   SetText("GR_ed_rst", "");
   g_warnLDay = 0; g_warnGDay = 0;
   GlobalVariableDel(GVKey("lock"));
   GVSet("base_day", (double)DayStart());
   GVSet("base", DayPnlRaw());
   SetAlert("Dia reiniciado");
}

//+------------------------------------------------------------------+
//| UI                                                               |
//+------------------------------------------------------------------+
void MkRect(const string n, const int x, const int y, const int w, const int h)
{
   ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'28,30,38');
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, C'70,74,90');
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
}

void MkLabel(const string n, const string t, const int x, const int y, const color c = clrWhiteSmoke, const int sz = 9)
{
   ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, sz);
   ObjectSetString(0, n, OBJPROP_FONT, "Segoe UI");
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
}

void MkEdit(const string n, const string t, const int x, const int y, const int w)
{
   ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, 20);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_RIGHT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrBlack);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'245,245,245');
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, C'70,74,90');
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
}

void MkBtn(const string n, const string t, const int x, const int y, const int w, const int h, const color bg)
{
   ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, C'70,74,90');
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
}

void BuildUi()
{
   int X = g_px, Y = g_py, W = PNL_W;
   MkRect("GR_bg", X, Y, W, g_panelH);

   string mm = "";
   ENUM_ACCOUNT_MARGIN_MODE m = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(m == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) mm = "HEDGING";
   else if(m == ACCOUNT_MARGIN_MODE_RETAIL_NETTING) mm = "NETTING";
   else mm = "EXCHANGE";
   MkLabel("GR_title", "GaboRisk MT5 v1.3  " + _Symbol + "  [" + mm + "]", X + 10, Y + 6, clrWhite, 9);
   MkLabel("GR_grip", "::::", X + W - 32, Y + 6, C'120,126,150', 9);

   int y0 = Y + 30, dy = 25;
   // --- uso diario
   MkLabel("GR_l_risk",  "Riesgo $",            X + 10, y0 + 0 * dy + 2);
   MkLabel("GR_l_profit","Profit $",            X + 10, y0 + 1 * dy + 2);
   MkLabel("GR_l_lots",  "Lotes",               X + 10, y0 + 2 * dy + 2);
   MkEdit("GR_ed_risk",  "", X + 170, y0 + 0 * dy, 84);
   MkBtn ("GR_btn_rmode","USD", X + 258, y0 + 0 * dy, 52, 20, C'60,64,80');
   MkEdit("GR_ed_profit","", X + 170, y0 + 1 * dy, 140);
   MkEdit("GR_ed_lots",  "", X + 100, y0 + 2 * dy, 66);
   MkBtn ("GR_btn_auto", "AUTO", X + 170, y0 + 2 * dy, 140, 20, C'40,90,150');

   int yb = y0 + 3 * dy + 8;
   MkBtn("GR_btn_buy",   "BUY",  X + 10,  yb, 145, 30, C'20,120,70');
   MkBtn("GR_btn_sell",  "SELL", X + 165, yb, 145, 30, C'170,40,50');
   yb += 36;
   MkBtn("GR_btn_flip",  "Pasar a SELL (SL arriba)", X + 10, yb, 300, 22, C'60,64,80');
   yb += 28;
   MkBtn("GR_btn_be",    "BE ya",          X + 10,  yb, 145, 26, C'60,64,80');
   MkBtn("GR_btn_trail", "Trailing OFF",   X + 165, yb, 145, 26, C'60,64,80');
   yb += 32;
   MkBtn("GR_btn_close", "Cerrar todo",    X + 10,  yb, 145, 26, C'60,64,80');
   MkBtn("GR_btn_cfg",   "Config  v",      X + 165, yb, 145, 26, C'60,64,80');
   yb += 34;

   // --- configuracion (se despliega con el boton Config)
   int yc = yb;
   MkLabel("GR_l_cush",  "Colchon BE $",        X + 10, yc + 0 * dy + 2);
   MkLabel("GR_l_be",    "BE auto $ (0=off)",   X + 10, yc + 1 * dy + 2);
   MkLabel("GR_l_tstart","Trail auto $ (0=off)", X + 10, yc + 2 * dy + 2);
   MkLabel("GR_l_trail", "Trail persigue %",    X + 10, yc + 3 * dy + 2);
   MkLabel("GR_l_maxl",  "Max. lotes (0=off)",  X + 10, yc + 4 * dy + 2);
   MkLabel("GR_l_limp",  "Ganancia max. $",     X + 10, yc + 5 * dy + 2);
   MkLabel("GR_l_liml",  "Perdida max. $",      X + 10, yc + 6 * dy + 2);
   MkEdit("GR_ed_cush",  "", X + 170, yc + 0 * dy, 140);
   MkEdit("GR_ed_be",    "", X + 170, yc + 1 * dy, 140);
   MkEdit("GR_ed_tstart","", X + 170, yc + 2 * dy, 140);
   MkEdit("GR_ed_trail", "", X + 170, yc + 3 * dy, 140);
   MkEdit("GR_ed_maxl",  "", X + 170, yc + 4 * dy, 140);
   MkEdit("GR_ed_limp",  "", X + 170, yc + 5 * dy, 140);
   MkEdit("GR_ed_liml",  "", X + 170, yc + 6 * dy, 140);
   MkLabel("GR_l_font",  "Letra del estado",    X + 10, yc + 7 * dy + 2);
   MkBtn ("GR_btn_font", "Normal", X + 170, yc + 7 * dy, 140, 20, C'60,64,80');
   MkLabel("GR_l_rst",   "Para reiniciar el dia escribi REINICIAR:", X + 10, yc + 8 * dy + 2, C'200,205,220', 8);
   MkEdit("GR_ed_rst",   "", X + 10, yc + 8 * dy + 22, 145);
   MkBtn ("GR_btn_reset","Reiniciar dia", X + 165, yc + 8 * dy + 19, 145, 26, C'120,50,55');
   ObjectSetString(0, "GR_ed_tstart", OBJPROP_TOOLTIP, "0 = lo prendes vos con el boton Trailing");
   ObjectSetString(0, "GR_ed_be",     OBJPROP_TOOLTIP, "0 = usas el boton BE ya");
   g_cfgBase = yc - Y;
   g_cfgH = 8 * dy + 52;
   g_infoY = g_cfgBase;
   g_panelH = g_infoY + 3 * 16 + 8;
   ObjectSetInteger(0, "GR_bg", OBJPROP_YSIZE, g_panelH);
   for(int i = 0; i < NLINES; i++)
      MkLabel("GR_t" + IntegerToString(i), " ", X + 10, Y + g_infoY + i * 16, C'200,205,220', 8);
}

void ApplyCfgVisibility()
{
   long tf = g_cfgOpen ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS;
   for(int i = 0; i < ArraySize(g_cfgObj); i++)
      ObjectSetInteger(0, g_cfgObj[i], OBJPROP_TIMEFRAMES, tf);
   SetText("GR_btn_cfg", g_cfgOpen ? "Config  ^" : "Config  v");
   ObjectSetInteger(0, "GR_btn_cfg", OBJPROP_BGCOLOR, g_cfgOpen ? C'40,90,150' : C'60,64,80');
   g_infoY = g_cfgBase + (g_cfgOpen ? g_cfgH : 0);
}

void UpdateFontBtn()
{
   string t = (g_infoSz >= 12) ? "Muy grande" : (g_infoSz >= 10 ? "Grande" : "Normal");
   SetText("GR_btn_font", t);
}

void ToggleFont()
{
   g_infoSz = (g_infoSz >= 12) ? 8 : g_infoSz + 2;
   GVSet("infosz", g_infoSz);
   UpdateFontBtn();
}

void ToggleCfg()
{
   g_cfgOpen = !g_cfgOpen;
   GVSet("cfgopen", g_cfgOpen ? 1 : 0);
   ApplyCfgVisibility();
}

void WriteFields()
{
   SetText("GR_ed_risk",   DoubleToString(g_riskIsPct ? g_riskPct : g_risk, 2));
   SetText("GR_ed_profit", DoubleToString(g_profit, 2));
   if(!g_auto) SetText("GR_ed_lots", DoubleToString(g_lots, LotDigits()));
   SetText("GR_ed_cush",   DoubleToString(g_cushion, 2));
   SetText("GR_ed_be",     DoubleToString(g_be, 2));
   SetText("GR_ed_tstart", DoubleToString(g_trailStart, 2));
   SetText("GR_ed_trail",  DoubleToString(g_trailPct, 0));
   SetText("GR_ed_maxl",   DoubleToString(g_maxLots, LotDigits()));
   SetText("GR_ed_limp",   DoubleToString(g_limP, 2));
   SetText("GR_ed_liml",   DoubleToString(g_limL, 2));
}

void ReadFields()
{
   double rv  = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_risk",   OBJPROP_TEXT)));
   if(g_riskIsPct) g_riskPct = MathMin(rv, 100.0); else g_risk = rv;
   g_profit   = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_profit", OBJPROP_TEXT)));
   if(!g_auto)
   {
      double l = ParseNum(ObjectGetString(0, "GR_ed_lots", OBJPROP_TEXT));
      g_lots = (l > 0 ? MathMax(g_minLot, FloorLots(l)) : g_minLot);
   }
   g_cushion  = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_cush",  OBJPROP_TEXT)));
   g_be       = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_be",    OBJPROP_TEXT)));
   g_trailStart = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_tstart", OBJPROP_TEXT)));
   g_trailPct = MathMin(100.0, MathMax(1.0, ParseNum(ObjectGetString(0, "GR_ed_trail", OBJPROP_TEXT))));
   g_maxLots  = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_maxl",  OBJPROP_TEXT)));
   g_limP     = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_limp",  OBJPROP_TEXT)));
   g_limL     = MathMax(0.0, ParseNum(ObjectGetString(0, "GR_ed_liml",  OBJPROP_TEXT)));
   if(!g_auto) { double em = FloorLots(EffMaxLots()); if(g_lots > em) g_lots = em; }
   GVSet("risk", g_risk);
   GVSet("riskpct", g_riskPct);
   GVSet("riskmode", g_riskIsPct ? 1 : 0);
   GVSet("profit", g_profit);
   GVSet("cush", g_cushion);
   GVSet("trailpct", g_trailPct);
   GVSet("tstart", g_trailStart);
   GVSet("maxlots", g_maxLots);
   GVSet("limp", g_limP);
   GVSet("liml", g_limL);
   GVSet("lots_" + _Symbol, g_lots);
   GVSet("be", g_be);
   WriteFields();
}

void UpdateAutoBtn()
{
   SetText("GR_btn_auto", g_auto ? "AUTO (por SL)" : "MANUAL");
   ObjectSetInteger(0, "GR_btn_auto", OBJPROP_BGCOLOR, g_auto ? C'40,90,150' : C'110,80,30');
   ObjectSetInteger(0, "GR_ed_lots", OBJPROP_READONLY, g_auto);
   ObjectSetInteger(0, "GR_ed_lots", OBJPROP_BGCOLOR, g_auto ? C'200,200,205' : C'245,245,245');
}

void UpdateTrailBtn()
{
   SetText("GR_btn_trail", g_trail ? "Trailing ON" : "Trailing OFF");
   ObjectSetInteger(0, "GR_btn_trail", OBJPROP_BGCOLOR, g_trail ? C'40,90,150' : C'60,64,80');
}

//+------------------------------------------------------------------+
//| lineas y zonas                                                   |
//+------------------------------------------------------------------+
void MkLine(const string n, const double price, const color c)
{
   ObjectCreate(0, n, OBJ_HLINE, 0, 0, price);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_STYLE, STYLE_DASH);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, n, OBJPROP_BACK, true);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, true);
   ObjectSetString(0, n, OBJPROP_TEXT, (n == "GR_SL" ? "SL" : "TP"));
}

void DrawZone(const string n, const datetime t1, const datetime t2, const double p1, const double p2, const color c)
{
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, n, OBJPROP_FILL, true);
      ObjectSetInteger(0, n, OBJPROP_BACK, true);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   }
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_TIME, 0, t1);
   ObjectSetInteger(0, n, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, n, OBJPROP_PRICE, 0, p1);
   ObjectSetDouble(0, n, OBJPROP_PRICE, 1, p2);
}

void DeleteZones()
{
   ObjectDelete(0, "GR_zl");
   ObjectDelete(0, "GR_zg");
}

void HideLines()
{
   ObjectDelete(0, "GR_SL");
   ObjectDelete(0, "GR_TP");
   DeleteZones();
   g_slSet = 0; g_tpSet = 0;
}

// Aplica un nivel arrastrado por el usuario a la posicion abierta
bool ApplyLevel(const bool isSL, const double price)
{
   if(!SelectFirstPos()) return false;
   if(g_bMixed) { SetAlert("Posiciones LONG y SHORT a la vez: sin gestion automatica"); return false; }
   bool isLong = g_bLong;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minD = StopsMin();
   double lvl = Snap(price);
   bool valid;
   if(isSL) valid = isLong ? (lvl <= bid - minD) : (lvl >= ask + minD);
   else     valid = isLong ? (lvl >= ask + minD) : (lvl <= bid - minD);
   if(!valid) { SetAlert(isSL ? "SL invalido (muy cerca o del lado equivocado)" : "TP invalido (muy cerca o del lado equivocado)"); return false; }
   double nsl = isSL ? lvl : g_bSL;
   double ntp = isSL ? g_bTP : lvl;
   g_lastModMs = 0;
   if(!ModifyPos(nsl, ntp)) return false;
   ENUM_ORDER_TYPE t = isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double pr = 0;
   if(isSL)
   {
      if(OrderCalcProfit(t, _Symbol, g_bVol, g_bAvg, nsl, pr) && pr < 0) { if(g_riskIsPct) { double bs = RiskBase(); if(bs > 0) { g_riskPct = NormalizeDouble((-pr + CommUsd(g_bVol)) / bs * 100.0, 2); GVSet("riskpct", g_riskPct); } } else { g_risk = -pr + CommUsd(g_bVol); GVSet("risk", g_risk); } }
   }
   else
   {
      if(OrderCalcProfit(t, _Symbol, g_bVol, g_bAvg, ntp, pr) && pr > 0) { g_profit = MathMax(0.0, pr - CommUsd(g_bVol)); GVSet("profit", g_profit); }
   }
   WriteFields();
   return true;
}

void ApplyAndSync(const bool isSL, const double price)
{
   ApplyLevel(isSL, price);
   if(SelectFirstPos())
   {
      double lvl = isSL ? g_bSL : g_bTP;
      string n = isSL ? "GR_SL" : "GR_TP";
      if(lvl > 0 && ObjectFind(0, n) >= 0)
      {
         ObjectSetDouble(0, n, OBJPROP_PRICE, lvl);
         if(isSL) g_slSet = lvl; else g_tpSet = lvl;
      }
   }
}

void SyncLine(const string name, const double lvl, const color clr, double &setv, double &seen, int &stable, const bool isSL)
{
   if(lvl <= 0) { ObjectDelete(0, name); setv = 0; return; }
   if(ObjectFind(0, name) < 0) { MkLine(name, lvl, clr); setv = lvl; seen = lvl; stable = 0; return; }
   double cur = ObjectGetDouble(0, name, OBJPROP_PRICE);
   double h = g_tick * 0.5;
   if(MathAbs(cur - setv) <= h)
   {
      if(MathAbs(lvl - setv) > h) { ObjectSetDouble(0, name, OBJPROP_PRICE, lvl); setv = lvl; }
      stable = 0; seen = cur;
      return;
   }
   // el usuario la movio
   if(MathAbs(cur - seen) <= h) stable++; else { stable = 0; seen = cur; }
   if(stable >= 4) { stable = 0; ApplyAndSync(isSL, cur); }
}

void UpdatePosLines()
{
   double sl = g_bSL, tp = g_bTP, open = g_bAvg;
   bool isLong = g_bLong;
   datetime t0 = g_bTime;
   datetime t1 = TimeCurrent() + (datetime)(PeriodSeconds() * 25);
   SyncLine("GR_SL", sl, clrTomato,    g_slSet, g_slSeen, g_slStable, true);
   SyncLine("GR_TP", tp, clrLimeGreen, g_tpSet, g_tpSeen, g_tpStable, false);
   if(sl > 0)
   {
      bool loss = isLong ? (sl < open) : (sl > open);
      DrawZone("GR_zl", t0, t1, open, sl, loss ? InpZoneLoss : InpZoneGain);
   }
   else ObjectDelete(0, "GR_zl");
   if(tp > 0) DrawZone("GR_zg", t0, t1, open, tp, InpZoneGain); else ObjectDelete(0, "GR_zg");
}

void FlipSL()
{
   if(!g_auto) { SetAlert("Girar SL: solo en modo AUTO"); return; }
   if(g_posCount > 0) { SetAlert("Girar SL: hay una posicion abierta"); return; }
   if(ObjectFind(0, "GR_SL") < 0) return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;
   double sl = ObjectGetDouble(0, "GR_SL", OBJPROP_PRICE);
   double nsl = 0;
   if(sl < bid)      nsl = Snap(ask + (bid - sl));
   else if(sl > ask) nsl = Snap(bid - (sl - ask));
   else return;
   ObjectSetDouble(0, "GR_SL", OBJPROP_PRICE, nsl);
   g_slSet = nsl;
}

void UpdatePreview()
{
   g_planSide = 0; g_planLots = 0; g_planRisk = 0; g_planCapped = false;
   if(!g_auto) { HideLines(); return; }
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;
   if(ObjectFind(0, "GR_SL") < 0)
   {
      double sl0 = Snap(bid - bid * InpInitSlPct / 100.0);
      MkLine("GR_SL", sl0, clrTomato);
      g_slSet = sl0;
      ObjectDelete(0, "GR_TP");
      g_tpSet = 0;
   }
   double sl = ObjectGetDouble(0, "GR_SL", OBJPROP_PRICE);
   int side = 0;
   if(sl < bid) side = 1; else if(sl > ask) side = -1;
   g_planSide = side;
   SetText("GR_btn_flip", side < 0 ? "Pasar a BUY (SL abajo)" : "Pasar a SELL (SL arriba)");
   if(side == 0) { ObjectDelete(0, "GR_TP"); DeleteZones(); g_tpSet = 0; return; }
   bool isLong = (side > 0);
   // frenar el SL en el punto donde los lotes llegan al maximo permitido
   {
      double lotsCap = FloorLots(EffMaxLots());
      double ru = RiskUsd();
      double upuCap = UsdPerUnit(isLong, lotsCap);
      if(lotsCap >= g_minLot && ru > 0 && upuCap > 0)
      {
         double dmin = ru / upuCap;
         double ent = isLong ? ask : bid;
         double slim = Snap(isLong ? ent - dmin : ent + dmin);
         if(isLong && sl > slim)        { sl = slim; ObjectSetDouble(0, "GR_SL", OBJPROP_PRICE, sl); g_slSet = sl; }
         else if(!isLong && sl < slim)  { sl = slim; ObjectSetDouble(0, "GR_SL", OBJPROP_PRICE, sl); g_slSet = sl; }
      }
   }
   double real = 0;
   double lots = LotsForRisk(isLong, sl, RiskUsd(), real);
   g_planLots = lots; g_planRisk = real;
   g_planCapped = (g_maxLots > 0 && lots > 0 && lots >= FloorLots(EffMaxLots()) - 1e-9);
   if(lots <= 0) { ObjectDelete(0, "GR_TP"); DeleteZones(); g_tpSet = 0; return; }
   double upu = UsdPerUnit(isLong, lots);
   if(upu <= 0) return;
   double entry = isLong ? ask : bid;

   // si el usuario movio el TP, actualizar Profit $
   if(ObjectFind(0, "GR_TP") >= 0 && g_tpSet > 0)
   {
      double tpNow = ObjectGetDouble(0, "GR_TP", OBJPROP_PRICE);
      if(MathAbs(tpNow - g_tpSet) > g_tick * 0.5)
      {
         double d = isLong ? (tpNow - entry) : (entry - tpNow);
         if(d > 0) { g_profit = NormalizeDouble(MathMax(0.0, d * upu - CommUsd(lots)), 2); GVSet("profit", g_profit); SetText("GR_ed_profit", DoubleToString(g_profit, 2)); }
      }
   }
   double dist = (g_profit + CommUsd(lots)) / upu;
   double tp = Snap(isLong ? entry + dist : entry - dist);
   if(g_profit > 0)
   {
      if(ObjectFind(0, "GR_TP") < 0) MkLine("GR_TP", tp, clrLimeGreen);
      else if(MathAbs(ObjectGetDouble(0, "GR_TP", OBJPROP_PRICE) - tp) > g_tick * 0.5) ObjectSetDouble(0, "GR_TP", OBJPROP_PRICE, tp);
      g_tpSet = tp;
   }
   else { ObjectDelete(0, "GR_TP"); g_tpSet = 0; }

   datetime t0 = TimeCurrent(), t1 = TimeCurrent() + (datetime)(PeriodSeconds() * 25);
   DrawZone("GR_zl", t0, t1, entry, sl, InpZoneLoss);
   if(g_profit > 0) DrawZone("GR_zg", t0, t1, entry, tp, InpZoneGain); else ObjectDelete(0, "GR_zg");
}

//+------------------------------------------------------------------+
//| entradas                                                         |
//+------------------------------------------------------------------+
void Enter(const bool isLong)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
   { SetAlert("Trading no permitido (activar Algo Trading / cuenta)"); return; }
   if(IsLocked()) { SetAlert("Dia bloqueado por limite diario"); return; }
   if(InpMaxSpread > 0 && SpreadPts() > InpMaxSpread)
   { SetAlert("Spread " + DoubleToString(SpreadPts(), 0) + " pts, mayor al maximo (" + DoubleToString(InpMaxSpread, 0) + "): no entro"); return; }
   SelectFirstPos();
   if(g_posCount > 0)
   {
      if(g_auto) { SetAlert("Para sumar contratos pasá a MANUAL y cargá los lotes a agregar"); return; }
      if(g_bMixed || g_bLong != isLong) { SetAlert("Solo se suma en el mismo sentido (Cerrar todo para revertir)"); return; }
   }
   ReadFields();

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double entry = isLong ? ask : bid;
   double lots = 0, sl = 0, tp = 0, real = 0;
   double cap = FloorLots(EffMaxLots());
   if(g_maxLots > 0) cap = MathMin(cap, FloorLots(g_maxLots - g_bVol));
   if(cap < g_minLot - 1e-9)
   { SetAlert("Ya estas en el maximo de lotes (" + DoubleToString(g_maxLots, LotDigits()) + ")"); return; }

   if(g_auto)
   {
      if(ObjectFind(0, "GR_SL") < 0) { SetAlert("No hay linea de SL"); return; }
      double slLine = ObjectGetDouble(0, "GR_SL", OBJPROP_PRICE);
      if(isLong && slLine >= bid)  { SetAlert("Para BUY el SL va por debajo del precio"); return; }
      if(!isLong && slLine <= ask) { SetAlert("Para SELL el SL va por encima del precio"); return; }
      lots = LotsForRisk(isLong, slLine, RiskUsd(), real);
      sl = Snap(slLine);
      if(lots <= 0) { SetAlert("Con ese riesgo y distancia el lote queda menor al minimo (" + DoubleToString(g_minLot, LotDigits()) + ")"); return; }
   }
   else
   {
      lots = MathMin(MathMax(g_lots, g_minLot), cap);
      double u = UsdPerUnit(isLong, lots);
      if(u <= 0) { SetAlert("No se pudo calcular el valor del punto"); return; }
      double d = (RiskUsd() - CommUsd(lots)) / u;
      if(d <= 0) { SetAlert("La comision supera el riesgo cargado"); return; }
      sl = Snap(isLong ? entry - d : entry + d);
   }


   double upu = UsdPerUnit(isLong, lots);
   if(upu <= 0) { SetAlert("No se pudo calcular el TP"); return; }
   if(g_profit > 0)
   {
      double dt = (g_profit + CommUsd(lots)) / upu;
      tp = Snap(isLong ? entry + dt : entry - dt);
   }

   double minD = StopsMin();
   if(isLong)
   {
      if(bid - sl < minD)             { SetAlert("SL demasiado cerca del precio"); return; }
      if(tp > 0 && tp - ask < minD)   { SetAlert("TP demasiado cerca del precio"); return; }
   }
   else
   {
      if(sl - ask < minD)             { SetAlert("SL demasiado cerca del precio"); return; }
      if(tp > 0 && bid - tp < minD)   { SetAlert("TP demasiado cerca del precio"); return; }
   }

   double margin = 0;
   if(OrderCalcMargin(isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, entry, margin) && margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   { SetAlert("Margen libre insuficiente para " + DoubleToString(lots, LotDigits()) + " lotes"); return; }

   bool ok = isLong ? trade.Buy(lots, _Symbol, 0, sl, tp, "GaboRisk")
                    : trade.Sell(lots, _Symbol, 0, sl, tp, "GaboRisk");
   if(!ok) SetAlert("Orden rechazada: " + trade.ResultRetcodeDescription() + " (" + IntegerToString((int)trade.ResultRetcode()) + ")");
   else
   {
      SetAlert("");
      double px = trade.ResultPrice();
      WriteLog("ENTRADA", isLong ? "LONG" : "SHORT", lots, (px > 0 ? px : entry), sl, tp, EMPTY_VALUE, g_auto ? "AUTO" : "MANUAL");
   }
}

void ToggleAuto()
{
   g_auto = !g_auto;
   if(!g_auto)
   {
      if(g_planLots > 0) g_lots = g_planLots;
      HideLines();
   }
   UpdateAutoBtn();
   WriteFields();
}

void ToggleTrail()
{
   if(!SelectFirstPos()) { g_trail = false; SetAlert("El trailing se activa con una posicion abierta"); UpdateTrailBtn(); return; }
   g_trail = !g_trail;
   if(!g_trail) g_trailAutoDone = true;
   UpdateTrailBtn();
}

void BreakEvenNow()
{
   if(!SelectFirstPos()) { SetAlert("BE: no hay posicion abierta en este simbolo"); return; }
   if(g_bMixed)          { SetAlert("BE: hay LONG y SHORT a la vez, sin gestion"); return; }
   bool isLong = g_bLong;
   double open = g_bAvg, sl = g_bSL, tp = g_bTP;
   double upu = UsdPerUnit(isLong, g_bVol);
   if(upu <= 0) { SetAlert("BE: no se pudo calcular el valor del punto (OrderCalcProfit)"); Print("GaboRisk BE: UsdPerUnit=0 vol=", g_bVol); return; }
   double nsl = Snap(isLong ? open + g_cushion / upu : open - g_cushion / upu);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minD = StopsMin();
   bool valid  = isLong ? (nsl <= bid - minD) : (nsl >= ask + minD);
   bool better = (sl == 0) || (isLong ? nsl > sl : nsl < sl);
   Print("GaboRisk BE ya: ", (isLong ? "LONG" : "SHORT"), " prom=", DoubleToString(open, _Digits), " nivelBE=", DoubleToString(nsl, _Digits),
         " SLactual=", DoubleToString(sl, _Digits), " bid=", DoubleToString(bid, _Digits), " ask=", DoubleToString(ask, _Digits),
         " minDist=", DoubleToString(minD, _Digits), " valido=", valid, " mejora=", better);
   if(!better) { SetAlert("BE: el SL ya esta en " + DoubleToString(sl, _Digits) + ", igual o mejor que el BE (" + DoubleToString(nsl, _Digits) + ")"); return; }
   if(!valid)
   {
      double need = isLong ? nsl + minD : nsl - minD;
      SetAlert("BE: falta recorrido. BE=" + DoubleToString(nsl, _Digits) + ", el precio tiene que " + (isLong ? "superar " : "bajar de ") + DoubleToString(need, _Digits) + " (ahora " + DoubleToString(isLong ? bid : ask, _Digits) + ")");
      return;
   }
   g_lastModMs = 0;
   if(ModifyPos(nsl, tp))
   {
      g_beDone = true;
      SetAlert("BE aplicado en " + DoubleToString(nsl, _Digits));
      WriteLog("BE", isLong ? "LONG" : "SHORT", g_bVol, open, nsl, tp, EMPTY_VALUE, "BE ya");
   }
}

//+------------------------------------------------------------------+
//| gestion de la posicion: BE automatico y trailing                 |
//+------------------------------------------------------------------+
// Si por botones nativos se paso del Max. lotes: avisa y recorta el exceso (cierra desde la posicion mas nueva)
bool ReduceExcess()
{
   if(g_maxLots <= 0) return false;
   double lim = FloorLots(g_maxLots);
   if(g_bVol <= lim + 1e-9) return false;
   if(GetTickCount64() - g_lastCloseMs < 1500) return false;
   g_lastCloseMs = GetTickCount64();

   ulong    tks[];
   datetime tms[];
   double   vls[];
   int n = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      string sy = PositionGetSymbol(i);
      if(sy != _Symbol) continue;
      ArrayResize(tks, n + 1); ArrayResize(tms, n + 1); ArrayResize(vls, n + 1);
      tks[n] = (ulong)PositionGetInteger(POSITION_TICKET);
      tms[n] = (datetime)PositionGetInteger(POSITION_TIME);
      vls[n] = PositionGetDouble(POSITION_VOLUME);
      n++;
   }
   for(int a = 0; a < n - 1; a++)
      for(int b = a + 1; b < n; b++)
         if(tms[b] > tms[a] || (tms[b] == tms[a] && tks[b] > tks[a]))
         {
            ulong tk2 = tks[a]; tks[a] = tks[b]; tks[b] = tk2;
            datetime tm2 = tms[a]; tms[a] = tms[b]; tms[b] = tm2;
            double v2 = vls[a]; vls[a] = vls[b]; vls[b] = v2;
         }
   double left = g_bVol - lim;
   double closed = 0;
   for(int k = 0; k < n && left > 1e-9; k++)
   {
      double cut = MathMin(vls[k], CeilLots(left));
      if(vls[k] - cut < g_minLot - 1e-9) cut = vls[k];
      bool ok = (cut >= vls[k] - 1e-9) ? trade.PositionClose(tks[k]) : trade.PositionClosePartial(tks[k], cut);
      if(!ok)
      {
         SetAlert("Pasaste el Max. lotes y no pude recortar: " + trade.ResultRetcodeDescription());
         Print("GaboRisk ReduceExcess fallo #", tks[k], ": ", trade.ResultRetcodeDescription(), " (", (int)trade.ResultRetcode(), ") cut=", cut);
         return false;
      }
      closed += cut;
      left -= cut;
   }
   if(closed > 0)
   {
      SetAlert("Pasaste el Max. lotes (" + DoubleToString(lim, LotDigits()) + "): recorte " + DoubleToString(closed, LotDigits()) + " lotes de exceso");
      return true;
   }
   return false;
}

// Mantiene el riesgo total y el objetivo en USD cuando cambia la cantidad (como NT)
bool EnforceRisk()
{
   if(RiskUsd() <= 0) return false;
   string sig = IntegerToString(g_posCount) + "|" + DoubleToString(g_bVol, LotDigits()) + "|" + DoubleToString(g_bAvg, _Digits);
   if(sig != g_rbSig) { g_rbSig = sig; g_rbTries = 0; }
   bool first = (g_sig == "");
   bool needs = (g_bSL <= 0) || (first && g_profit > 0 && g_bTP <= 0) || g_bSlDiff || (!first && sig != g_sig);
   if(!needs) { g_sig = sig; return false; }
   if(g_rbTries >= 5) return false;
   double upu = UsdPerUnit(g_bLong, g_bVol);
   if(upu <= 0) return false;
   double sd  = (RiskUsd() - CommUsd(g_bVol)) / upu;
   if(sd <= 0) { g_rbTries++; SetAlert("La comision supera el riesgo cargado"); return false; }
   double nsl = Snap(g_bLong ? g_bAvg - sd : g_bAvg + sd);
   double ntp = 0;
   if(g_profit > 0) ntp = Snap(g_bLong ? g_bAvg + (g_profit + CommUsd(g_bVol)) / upu : g_bAvg - (g_profit + CommUsd(g_bVol)) / upu);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minD = StopsMin();
   bool slOk = g_bLong ? (nsl <= bid - minD) : (nsl >= ask + minD);
   if(!slOk)
   {
      g_rbTries++;
      SetAlert("No se pudo reajustar el SL: el precio ya paso el nivel de riesgo. Cerra o ajusta a mano.");
      return false;
   }
   if(ntp > 0)
   {
      bool tpOk = g_bLong ? (ntp >= ask + minD) : (ntp <= bid - minD);
      if(!tpOk) ntp = 0;
   }
   g_lastModMs = 0;
   if(ModifyPos(nsl, ntp))
   {
      g_sig = sig; g_rbTries = 0; g_beDone = false; g_trailAutoDone = false;
      SetAlert("Riesgo reajustado: " + IntegerToString(g_posCount) + " pos., " + DoubleToString(g_bVol, LotDigits()) + " lotes, riesgo total " + Usd(-RiskUsd()));
      WriteLog("REAJUSTE", g_bLong ? "LONG" : "SHORT", g_bVol, g_bAvg, nsl, ntp, EMPTY_VALUE, "riesgo reajustado");
      return true;
   }
   g_rbTries++;
   return false;
}

void ManagePosition()
{
   if(!SelectFirstPos())
   {
      if(g_trail) { g_trail = false; UpdateTrailBtn(); }
      g_sig = ""; g_rbTries = 0; g_rbSig = ""; g_trailAutoDone = false;
      return;
   }
   if(g_bMixed) { SetAlert("Posiciones LONG y SHORT a la vez: sin gestion automatica"); return; }
   if(ReduceExcess()) return;
   if(EnforceRisk()) return;

   bool isLong = g_bLong;
   double open = g_bAvg, sl = g_bSL, tp = g_bTP, vol = g_bVol, prof = g_bProfit;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double upu = UsdPerUnit(isLong, vol);
   if(upu <= 0) return;
   double cush = g_cushion / upu;
   double minD = StopsMin();
   double h = g_tick * 0.5;

   // Break-even automatico (una vez por canasta)
   if(g_be > 0 && !g_beDone && prof >= g_be)
   {
      double nsl = Snap(isLong ? open + cush : open - cush);
      bool better = (sl == 0) || (isLong ? nsl > sl + h : nsl < sl - h);
      bool valid  = isLong ? (nsl <= bid - minD) : (nsl >= ask + minD);
      if(!better) g_beDone = true;
      else if(valid)
      {
         if(ModifyPos(nsl, tp)) { g_beDone = true; WriteLog("BE", isLong ? "LONG" : "SHORT", vol, open, nsl, tp, EMPTY_VALUE, "BE auto"); }
         return;
      }
   }

   // Trailing: arranca con la mitad del Profit $, persigue a g_trailPct % del Profit $
   double tStart = (g_trailStart > 0) ? g_trailStart : g_profit * 0.5;
   if(g_trailStart > 0 && !g_trail && !g_trailAutoDone && prof >= g_trailStart)
   {
      g_trail = true; g_trailAutoDone = true; UpdateTrailBtn();
      SetAlert("Trailing activado solo al llegar a +$" + DoubleToString(g_trailStart, 0));
   }
   if(g_trail && g_profit > 0)
   {
      if(prof >= tStart)
      {
         double dist = (g_trailPct / 100.0 * g_profit) / upu;
         double nsl  = isLong ? bid - dist : ask + dist;
         double flr  = isLong ? open + cush : open - cush;
         nsl = isLong ? MathMax(nsl, flr) : MathMin(nsl, flr);
         nsl = Snap(nsl);
         bool better = (sl == 0) || (isLong ? nsl > sl + h : nsl < sl - h);
         bool valid  = isLong ? (nsl <= bid - minD) : (nsl >= ask + minD);
         if(better && valid) ModifyPos(nsl, tp);
      }
   }
}

//+------------------------------------------------------------------+
//| textos de estado                                                 |
//+------------------------------------------------------------------+
void AddWrapped(const string text, const color c, const int maxc0 = 50)
{
   int maxc = (int)MathFloor(maxc0 * 8.0 / g_infoSz);
   string t = text;
   while(StringLen(t) > 0 && g_tn < NLINES)
   {
      if(StringLen(t) <= maxc) { g_tl[g_tn] = t; g_tc[g_tn] = c; g_tn++; break; }
      int cut = maxc;
      for(int i = maxc; i > 12; i--)
         if(StringGetCharacter(t, i) == ' ') { cut = i; break; }
      g_tl[g_tn] = StringSubstr(t, 0, cut); g_tc[g_tn] = c; g_tn++;
      t = StringSubstr(t, cut);
      StringTrimLeft(t);
   }
}

void PaintInfo()
{
   for(int i = 0; i < NLINES; i++)
   {
      string n = "GR_t" + IntegerToString(i);
      if(i < g_tn) { SetText(n, g_tl[i]); ObjectSetInteger(0, n, OBJPROP_COLOR, g_tc[i]); }
      else SetText(n, " ");
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, g_py + g_infoY + i * InfoLineH());
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, g_infoSz);
   }
   g_panelH = g_infoY + MathMax(g_tn, 1) * InfoLineH() + 8;
   ObjectSetInteger(0, "GR_bg", OBJPROP_YSIZE, g_panelH);
}

void UpdateRiskLabel()
{
   if(g_riskIsPct)
   {
      SetText("GR_l_risk", "Riesgo % (= $" + DoubleToString(RiskUsd(), 2) + ")");
      SetText("GR_btn_rmode", "%");
      ObjectSetInteger(0, "GR_btn_rmode", OBJPROP_BGCOLOR, C'110,80,30');
   }
   else
   {
      SetText("GR_l_risk", "Riesgo $");
      SetText("GR_btn_rmode", "USD");
      ObjectSetInteger(0, "GR_btn_rmode", OBJPROP_BGCOLOR, C'60,64,80');
   }
}

void ToggleRiskMode()
{
   double bs = RiskBase();
   if(!g_riskIsPct)
   {
      if(bs > 0) g_riskPct = MathMin(100.0, MathMax(0.01, NormalizeDouble(g_risk / bs * 100.0, 2)));
      g_riskIsPct = true;
   }
   else
   {
      g_risk = NormalizeDouble(RiskUsd(), 2);
      g_riskIsPct = false;
   }
   GVSet("risk", g_risk);
   GVSet("riskpct", g_riskPct);
   GVSet("riskmode", g_riskIsPct ? 1 : 0);
   WriteFields();
   UpdateRiskLabel();
}

void UpdateInfo()
{
   string l1 = "", l2 = "", l5 = "";
   if(SelectFirstPos())
   {
      ENUM_ORDER_TYPE t = g_bLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(g_bMixed) l1 = "OJO: posiciones LONG y SHORT a la vez, sin gestion automatica";
      else
      {
         l1 = (g_bLong ? "LONG " : "SHORT ") + DoubleToString(g_bVol, LotDigits()) + " lotes";
         if(g_posCount > 1) l1 += " (" + IntegerToString(g_posCount) + " pos.)";
         l1 += " | P/L " + Usd(g_bProfit);
         double ps = 0, pt = 0;
         string s1 = "SL: sin", s2 = "TP: sin";
         if(g_bSL > 0 && OrderCalcProfit(t, _Symbol, g_bVol, g_bAvg, g_bSL, ps)) s1 = "SL " + Usd(ps);
         if(g_bTP > 0 && OrderCalcProfit(t, _Symbol, g_bVol, g_bAvg, g_bTP, pt)) s2 = "TP " + Usd(pt);
         l2 = s1 + "  |  " + s2;
         if(ps < 0 && pt > 0) l2 += "  |  R:R 1:" + DoubleToString(pt / -ps, 2);
         double uu = UsdPerUnit(g_bLong, g_bVol);
         if(uu > 0) l2 += "  |  BE@" + DoubleToString(Snap(g_bLong ? g_bAvg + g_cushion / uu : g_bAvg - g_cushion / uu), _Digits);
         l5 = "Trail " + (g_trail ? "ON" : "OFF");
         if(g_trail)
         {
            if(g_profit <= 0) l5 += ": Profit $ = 0, no arranca";
            else
            {
               double ts = (g_trailStart > 0) ? g_trailStart : g_profit * 0.5;
               l5 += ": arranca en +$" + DoubleToString(ts, 0) + (g_trailStart > 0 ? " (valor cargado)" : " (mitad del Profit $)") + ", ahora " + Usd(g_bProfit);
            }
         }
         else if(g_trailStart > 0) l5 += ": se activa solo en +$" + DoubleToString(g_trailStart, 0) + ", ahora " + Usd(g_bProfit);
         if(g_be > 0) l5 += "  |  BE auto +$" + DoubleToString(g_be, 0) + (g_beDone ? " hecho" : "");
      }
   }
   else if(g_auto)
   {
      if(g_planSide == 0)      l1 = "Mové la linea roja: abajo = BUY, arriba = SELL";
      else if(g_planLots <= 0) l1 = "Lote menor al minimo para ese riesgo/distancia";
      else
      {
         l1 = (g_planSide > 0 ? "BUY " : "SELL ") + DoubleToString(g_planLots, LotDigits()) + " lotes | riesgo real " + Usd(-g_planRisk);
         if(g_planCapped) l2 = "SL frenado por Max. lotes (" + DoubleToString(g_maxLots, LotDigits()) + ")  |  TP objetivo " + Usd(g_profit) + RRtxt(g_profit, g_planRisk);
         else l2 = "TP objetivo " + Usd(g_profit) + RRtxt(g_profit, g_planRisk);
      }
      SetText("GR_ed_lots", g_planLots > 0 ? DoubleToString(g_planLots, LotDigits()) : "-");
   }
   else l1 = "Modo MANUAL: lotes fijos, SL/TP se calculan al entrar";

   string day = "Dia: " + Usd(g_dayPnl) + "  |  Lim +" + DoubleToString(g_limP, 0) + " / -" + DoubleToString(g_limL, 0) + "  |  " + (IsLocked() ? "BLOQUEADO" : (DayNear() ? "CERCA DEL LIMITE" : "libre"));
   if(g_alert != "" && GetTickCount64() - g_alertMs > 10000 && !IsLocked()) g_alert = "";
   g_tn = 0;
   AddWrapped(l1, C'200,205,220');
   AddWrapped(l2, C'200,205,220');
   AddWrapped(l5, C'200,205,220');
   AddWrapped(day, DayNear() ? clrOrange : C'200,205,220');
   if(InpMaxSpread > 0 && SpreadPts() > InpMaxSpread)
      AddWrapped("Spread alto: " + DoubleToString(SpreadPts(), 0) + " pts (max " + DoubleToString(InpMaxSpread, 0) + "): entrada bloqueada", clrOrange);
   AddWrapped(g_alert, clrTomato);
   PaintInfo();
   UpdateRiskLabel();
}

void Step()
{
   CheckDay();
   ManagePosition();
   if(SelectFirstPos())
   {
      if(!g_hadPos) { HideLines(); g_hadPos = true; }
      if(g_bVol > g_logMaxVol) g_logMaxVol = g_bVol;
      g_logSide = g_bLong ? "LONG" : "SHORT";
      if(g_logStart == 0 || g_bTime < g_logStart) g_logStart = g_bTime;
      if(g_auto) SetText("GR_ed_lots", DoubleToString(g_bVol, LotDigits()));
      UpdatePosLines();
   }
   else
   {
      if(g_hadPos) { HideLines(); g_hadPos = false; g_beDone = false; g_cleanPend = true; g_cleanTries = 0; g_cleanMs = 0; LogClose(); }
      CleanPendingsAfterFlat();
      UpdatePreview();
   }
   UpdateInfo();
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| eventos                                                          |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| panel movible: se arrastra desde la barra del titulo             |
//+------------------------------------------------------------------+
void MovePanelTo(int nx, int ny)
{
   int w = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int h = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   nx = MathMax(0, MathMin(nx, w - PNL_W));
   ny = MathMax(0, MathMin(ny, h - g_panelH));
   int ddx = nx - g_px, ddy = ny - g_py;
   if(ddx == 0 && ddy == 0) return;
   int total = ObjectsTotal(0, -1, -1);
   for(int i = 0; i < total; i++)
   {
      string n = ObjectName(0, i, -1, -1);
      if(StringFind(n, "GR_") != 0) continue;
      long ty = ObjectGetInteger(0, n, OBJPROP_TYPE);
      if(ty != OBJ_LABEL && ty != OBJ_EDIT && ty != OBJ_BUTTON && ty != OBJ_RECTANGLE_LABEL) continue;
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, ObjectGetInteger(0, n, OBJPROP_XDISTANCE) + ddx);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, ObjectGetInteger(0, n, OBJPROP_YDISTANCE) + ddy);
   }
   g_px = nx; g_py = ny;
   ChartRedraw();
}

void HandleMouse(const int x, const int y, const uint flags)
{
   bool down = ((flags & 1) != 0);
   if(down && !g_wasDown && !g_drag)
   {
      if(x >= g_px && x <= g_px + PNL_W && y >= g_py && y <= g_py + 26)
      {
         g_drag = true;
         g_dx = x - g_px;
         g_dy = y - g_py;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
      }
   }
   else if(g_drag && down) MovePanelTo(x - g_dx, y - g_dy);
   if(g_drag && !down)
   {
      g_drag = false;
      ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
      GVSet("px", g_px);
      GVSet("py", g_py);
   }
   g_wasDown = down;
}

int OnInit()
{
   g_tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(g_tick <= 0) g_tick = _Point;
   g_stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(g_stepLot <= 0) g_stepLot = 0.01;
   g_minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   trade.SetTypeFillingBySymbol(_Symbol);

   g_risk     = GVGet("risk", InpDefRisk);
   g_riskPct  = GVGet("riskpct", InpDefRiskPct);
   g_riskIsPct = (GVGet("riskmode", 0) > 0.5);
   g_profit   = GVGet("profit", InpDefProfit);
   g_cushion  = GVGet("cush", InpDefCushion);
   g_trailPct = GVGet("trailpct", InpDefTrailPct);
   g_trailStart = GVGet("tstart", 0);
   g_maxLots  = GVGet("maxlots", 0);
   g_limP     = GVGet("limp", 0);
   g_limL     = GVGet("liml", 0);
   g_lots     = MathMax(g_minLot, FloorLots(GVGet("lots_" + _Symbol, g_minLot)));
   g_be       = GVGet("be", 0);
   g_cfgOpen  = (GVGet("cfgopen", 0) > 0.5);
   g_infoSz   = (int)GVGet("infosz", 8);
   if(g_infoSz != 10 && g_infoSz != 12) g_infoSz = 8;

   g_px = (int)GVGet("px", InpPanelX);
   g_py = (int)GVGet("py", InpPanelY);
   if(g_px < 0) g_px = 0;
   if(g_py < 0) g_py = 0;
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   BuildUi();
   ApplyCfgVisibility();
   UpdateFontBtn();
   WriteFields();
   UpdateAutoBtn();
   UpdateTrailBtn();
   UpdateRiskLabel();
   EventSetMillisecondTimer(200);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, false);
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   ObjectsDeleteAll(0, "GR_");
   ChartRedraw();
}

void OnTimer() { Step(); }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      HandleMouse((int)lparam, (int)dparam, (uint)StringToInteger(sparam));
   }
   else if(id == CHARTEVENT_OBJECT_ENDEDIT)
   {
      if(StringFind(sparam, "GR_ed_") == 0) { ReadFields(); Step(); }
   }
   else if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == "GR_btn_buy")        Enter(true);
      else if(sparam == "GR_btn_sell")  Enter(false);
      else if(sparam == "GR_btn_flip")  FlipSL();
      else if(sparam == "GR_btn_auto")  ToggleAuto();
      else if(sparam == "GR_btn_rmode") ToggleRiskMode();
      else if(sparam == "GR_btn_be")    BreakEvenNow();
      else if(sparam == "GR_btn_trail") ToggleTrail();
      else if(sparam == "GR_btn_close") { CloseAllPositions(true); DeleteAllPendings(true); }
      else if(sparam == "GR_btn_cfg")   ToggleCfg();
      else if(sparam == "GR_btn_font")  ToggleFont();
      else if(sparam == "GR_btn_reset") ResetDay();
      if(StringFind(sparam, "GR_btn_") == 0) ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      Step();
   }
   else if(id == CHARTEVENT_OBJECT_DRAG)
   {
      if(sparam == "GR_SL" || sparam == "GR_TP")
      {
         if(SelectFirstPos())
            ApplyAndSync(sparam == "GR_SL", ObjectGetDouble(0, sparam, OBJPROP_PRICE));
         Step();
      }
   }
}
//+------------------------------------------------------------------+
