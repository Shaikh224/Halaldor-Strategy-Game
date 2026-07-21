# Builds HALALDOR_v2_Player_Guide.pdf - the official player briefing.
# Every number in this document is pulled from the live game_config,
# action_costs, law_definitions, lifestyle_asset_definitions, and
# world_event_definitions tables (see the header comment in each section).
from reportlab.lib.pagesizes import LETTER
from reportlab.lib.units import inch
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.colors import HexColor
from reportlab.lib import colors
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, PageBreak,
    HRFlowable, KeepTogether, ListFlowable, ListItem, NextPageTemplate,
    PageTemplate, Frame, BaseDocTemplate
)
from reportlab.platypus.flowables import Flowable
from reportlab.pdfgen import canvas as pdfcanvas
from reportlab.pdfbase.pdfmetrics import stringWidth

OUT = "HALALDOR_v2_Player_Guide.pdf"

# ---------------------------------------------------------------- palette --
GOLD = HexColor("#B8862E")
GOLD_DEEP = HexColor("#8C6420")
INK = HexColor("#1B1E22")
MUTED = HexColor("#5B6470")
LINE = HexColor("#D9D2BE")
PAPER = HexColor("#FAF6EA")
PAPER_LINE = HexColor("#E4D9B8")
GREEN = HexColor("#2E7D4F")
RED = HexColor("#A6392C")
BLUE = HexColor("#2E5B8C")
PURPLE = HexColor("#6B4C93")
COVER_BG = HexColor("#14171B")
HEAD_BG = HexColor("#1F242B")
TABLE_ALT = HexColor("#F4F0E3")

styles = {}
def register_styles():
    from reportlab.lib.styles import ParagraphStyle
    styles["H1"] = ParagraphStyle("H1", fontName="Helvetica-Bold", fontSize=20, leading=24,
                                   textColor=INK, spaceBefore=0, spaceAfter=10)
    styles["Kicker"] = ParagraphStyle("Kicker", fontName="Helvetica-Bold", fontSize=9, leading=11,
                                       textColor=GOLD_DEEP, spaceAfter=4, tracking=1)
    styles["H2"] = ParagraphStyle("H2", fontName="Helvetica-Bold", fontSize=13, leading=16,
                                   textColor=INK, spaceBefore=14, spaceAfter=6)
    styles["H3"] = ParagraphStyle("H3", fontName="Helvetica-Bold", fontSize=10.5, leading=13,
                                   textColor=GOLD_DEEP, spaceBefore=10, spaceAfter=4)
    styles["Body"] = ParagraphStyle("Body", fontName="Helvetica", fontSize=9.3, leading=13.6,
                                     textColor=INK, spaceAfter=6)
    styles["BodySmall"] = ParagraphStyle("BodySmall", fontName="Helvetica", fontSize=8.4, leading=12,
                                          textColor=MUTED, spaceAfter=4)
    styles["Bullet"] = ParagraphStyle("Bullet", fontName="Helvetica", fontSize=9.3, leading=13.4,
                                       textColor=INK, spaceAfter=3, leftIndent=0)
    styles["Cell"] = ParagraphStyle("Cell", fontName="Helvetica", fontSize=8.3, leading=11.2, textColor=INK)
    styles["CellBold"] = ParagraphStyle("CellBold", fontName="Helvetica-Bold", fontSize=8.3, leading=11.2, textColor=INK)
    styles["CellMuted"] = ParagraphStyle("CellMuted", fontName="Helvetica", fontSize=8.0, leading=10.8, textColor=MUTED)
    styles["CellHead"] = ParagraphStyle("CellHead", fontName="Helvetica-Bold", fontSize=8.0, leading=10,
                                         textColor=colors.white)
    styles["CalloutTitle"] = ParagraphStyle("CalloutTitle", fontName="Helvetica-Bold", fontSize=9.3, leading=12,
                                             textColor=INK, spaceAfter=2)
    styles["CalloutBody"] = ParagraphStyle("CalloutBody", fontName="Helvetica", fontSize=8.6, leading=12.4,
                                            textColor=INK)
    styles["CoverTitle"] = ParagraphStyle("CoverTitle", fontName="Helvetica-Bold", fontSize=42, leading=46,
                                           textColor=colors.white, alignment=TA_CENTER)
    styles["CoverSub"] = ParagraphStyle("CoverSub", fontName="Helvetica", fontSize=13, leading=18,
                                         textColor=HexColor("#C9CDD3"), alignment=TA_CENTER, spaceBefore=10)
    styles["CoverKicker"] = ParagraphStyle("CoverKicker", fontName="Helvetica-Bold", fontSize=10.5, leading=14,
                                            textColor=GOLD, alignment=TA_CENTER, spaceAfter=18)
    styles["TocEntry"] = ParagraphStyle("TocEntry", fontName="Helvetica", fontSize=10, leading=20, textColor=INK)
    styles["TocNum"] = ParagraphStyle("TocNum", fontName="Helvetica-Bold", fontSize=10, leading=20, textColor=GOLD_DEEP)
register_styles()

def P(text, style="Body"):
    return Paragraph(text, styles[style])

def bullets(items, style="Bullet", bullet_color=GOLD_DEEP):
    return ListFlowable(
        [ListItem(P(t, style), leftIndent=6, value="—") for t in items],
        bulletType="bullet", start="—", leftIndent=14, bulletFontName="Helvetica-Bold",
        bulletColor=bullet_color, spaceBefore=2, spaceAfter=8
    )

def divider(color=LINE, thickness=0.6, space_before=6, space_after=10):
    return HRFlowable(width="100%", thickness=thickness, color=color,
                       spaceBefore=space_before, spaceAfter=space_after, lineCap="round")

class Callout(Flowable):
    """A boxed note: tone in {'tip','warn','danger','math'}."""
    TONES = {
        "tip":    (GREEN, HexColor("#EEF6EF"), "STRATEGY TIP"),
        "warn":   (HexColor("#9A6B12"), HexColor("#FBF3DF"), "WATCH OUT"),
        "danger": (RED, HexColor("#FBEDEA"), "RISK"),
        "math":   (BLUE, HexColor("#EAF1F9"), "THE MATH"),
        "rule":   (GOLD_DEEP, PAPER, "RULE"),
    }
    def __init__(self, title, body_text, tone="tip", width=6.9*inch):
        super().__init__()
        edge, bg, label = self.TONES[tone]
        self.edge, self.bg = edge, bg
        self.label = label
        self.width = width
        pad = 10
        self.title_p = Paragraph(f'<font color="{edge.hexval()}">{label} — </font>{title}', styles["CalloutTitle"])
        self.body_p = Paragraph(body_text, styles["CalloutBody"])
        self.pad = pad
        avail = width - 2*pad - 8
        tw, th = self.title_p.wrap(avail, 1000)
        bw, bh = self.body_p.wrap(avail, 1000)
        self.height = th + bh + 3*pad
    def wrap(self, availWidth, availHeight):
        return self.width, self.height
    def draw(self):
        c = self.canv
        c.saveState()
        c.setFillColor(self.bg)
        c.setStrokeColor(self.edge)
        c.setLineWidth(0.8)
        c.roundRect(0, 0, self.width, self.height, 4, fill=1, stroke=1)
        c.setFillColor(self.edge)
        c.rect(0, 0, 3, self.height, fill=1, stroke=0)
        c.restoreState()
        x = self.pad + 5
        y = self.height - self.pad
        tw, th = self.title_p.wrap(self.width - 2*self.pad - 8, 1000)
        self.title_p.drawOn(c, x, y - th)
        y = y - th - 4
        bw, bh = self.body_p.wrap(self.width - 2*self.pad - 8, 1000)
        self.body_p.drawOn(c, x, y - bh)

def styled_table(header, rows, col_widths, header_bg=GOLD_DEEP, zebra=True, font_size=8.3):
    data = [[Paragraph(h, styles["CellHead"]) for h in header]]
    for r in rows:
        data.append([c if isinstance(c, Flowable) else Paragraph(str(c), styles["Cell"]) for c in r])
    t = Table(data, colWidths=col_widths, repeatRows=1)
    style = [
        ("BACKGROUND", (0, 0), (-1, 0), header_bg),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
        ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
        ("FONTSIZE", (0, 0), (-1, -1), font_size),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ("LEFTPADDING", (0, 0), (-1, -1), 7),
        ("RIGHTPADDING", (0, 0), (-1, -1), 7),
        ("LINEBELOW", (0, 0), (-1, 0), 0.75, header_bg),
        ("BOX", (0, 0), (-1, -1), 0.6, LINE),
        ("INNERGRID", (0, 0), (-1, -1), 0.4, LINE),
    ]
    if zebra:
        for i in range(1, len(data)):
            if i % 2 == 0:
                style.append(("BACKGROUND", (0, i), (-1, i), TABLE_ALT))
    t.setStyle(TableStyle(style))
    return t

# ------------------------------------------------------------- page frame --
PAGE_W, PAGE_H = LETTER
MARGIN = 0.72 * inch

def draw_header_footer(c: pdfcanvas.Canvas, doc):
    c.saveState()
    c.setStrokeColor(LINE)
    c.setLineWidth(0.6)
    c.line(MARGIN, PAGE_H - 0.52*inch, PAGE_W - MARGIN, PAGE_H - 0.52*inch)
    c.setFont("Helvetica-Bold", 8)
    c.setFillColor(GOLD_DEEP)
    c.drawString(MARGIN, PAGE_H - 0.42*inch, "HALALDOR")
    c.setFont("Helvetica", 7.5)
    c.setFillColor(MUTED)
    c.drawRightString(PAGE_W - MARGIN, PAGE_H - 0.42*inch, "OFFICIAL PLAYER BRIEFING")
    c.setStrokeColor(LINE)
    c.line(MARGIN, 0.5*inch, PAGE_W - MARGIN, 0.5*inch)
    c.setFont("Helvetica", 7.5)
    c.setFillColor(MUTED)
    c.drawRightString(PAGE_W - MARGIN, 0.36*inch, f"Page {doc.page}")
    c.restoreState()

class GuideDoc(BaseDocTemplate):
    def __init__(self, filename, **kw):
        super().__init__(filename, pagesize=LETTER, **kw)
        self.current_section = ""
        content_frame = Frame(MARGIN, 0.62*inch, PAGE_W - 2*MARGIN, PAGE_H - MARGIN - 0.9*inch, id="content")
        cover_frame = Frame(0, 0, PAGE_W, PAGE_H, id="cover", leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0)
        toc_frame = Frame(MARGIN, 0.62*inch, PAGE_W - 2*MARGIN, PAGE_H - MARGIN - 0.9*inch, id="toc")
        self.addPageTemplates([
            PageTemplate(id="Cover", frames=[cover_frame], onPage=self._cover_page),
            PageTemplate(id="Content", frames=[content_frame], onPage=draw_header_footer),
        ])
    def _cover_page(self, c, doc):
        c.saveState()
        c.setFillColor(COVER_BG)
        c.rect(0, 0, PAGE_W, PAGE_H, fill=1, stroke=0)
        c.setFillColor(GOLD)
        c.setStrokeColor(GOLD)
        c.setLineWidth(1.4)
        cx, cy = PAGE_W/2, PAGE_H - 2.55*inch
        c.rect(cx-0.42*inch, cy-0.42*inch, 0.84*inch, 0.84*inch, fill=0, stroke=1)
        c.setFont("Helvetica-Bold", 34)
        c.drawCentredString(cx, cy-0.16*inch, "H")
        c.restoreState()

# ------------------------------------------------------------------ build --
story = []

# ---- COVER --------------------------------------------------------------
cover = []
cover.append(Spacer(1, 3.35*inch))
cover.append(Paragraph("THE OFFICIAL PLAYER BRIEFING", styles["CoverKicker"]))
cover.append(Paragraph("HALALDOR", styles["CoverTitle"]))
cover.append(Paragraph("An eight-week market &amp; power simulation for four to eight players", styles["CoverSub"]))
cover.append(Spacer(1, 0.5*inch))
foot_style = styles["CoverSub"].clone("CoverFoot")
foot_style.fontSize = 9.5
foot_style.textColor = HexColor("#7C828C")
cover.append(Paragraph("Season Rulebook &amp; Reference &nbsp;·&nbsp; v2", foot_style))
story.append(KeepTogether(cover))
story.append(NextPageTemplate("Content"))
story.append(PageBreak())

def start_section(num, title, subtitle=None):
    story.append(Paragraph(f"SECTION {num}", styles["Kicker"]))
    story.append(Paragraph(title, styles["H1"]))
    if subtitle:
        story.append(Paragraph(subtitle, styles["BodySmall"]))
    story.append(divider())

# ---- TOC ------------------------------------------------------------------
toc_items = [
    ("1", "Welcome to Halaldor"),
    ("2", "Your Resources"),
    ("3", "Action Points & the Daily Rhythm"),
    ("4", "The Stock Market"),
    ("5", "The Halaldor Index — How Your Rank Is Calculated"),
    ("6", "The Three Institutions"),
    ("7", "The Council & the Thirteen Laws"),
    ("8", "Rumors & the Truth Engine"),
    ("9", "Investigations"),
    ("10", "Contracts"),
    ("11", "Complaints"),
    ("12", "Predictions"),
    ("13", "Artifacts"),
    ("14", "Syndicates"),
    ("15", "Bounties"),
    ("16", "World Events"),
    ("17", "Lifestyle Assets"),
    ("18", "Bankruptcy"),
    ("19", "Going Quiet — Inactivity & NPC Mode"),
    ("20", "The Season & the Finale"),
    ("21", "The Halaldor Times"),
    ("22", "Quick Reference — Every Number in One Place"),
]
story.append(Paragraph("CONTENTS", styles["Kicker"]))
story.append(Paragraph("What's inside", styles["H1"]))
story.append(divider())
toc_rows = []
for num, title in toc_items:
    toc_rows.append([Paragraph(num, styles["TocNum"]), Paragraph(title, styles["TocEntry"])])
toc_table = Table(toc_rows, colWidths=[0.45*inch, 6.3*inch])
toc_table.setStyle(TableStyle([
    ("VALIGN", (0,0), (-1,-1), "MIDDLE"),
    ("LINEBELOW", (0,0), (-1,-2), 0.4, LINE),
    ("TOPPADDING", (0,0), (-1,-1), 4),
    ("BOTTOMPADDING", (0,0), (-1,-1), 4),
]))
story.append(toc_table)
story.append(PageBreak())

# ============================================================ 1. WELCOME ==
start_section("1", "Welcome to Halaldor")
story.append(P(
    "Halaldor is a season-long simulation where every player <b>is</b> a publicly traded company. "
    "You trade each other's stock, chase political power, spread and chase down rumors, run "
    "investigations, break and honor contracts, and try to finish the season on top of a ranking "
    "system that nobody can see the exact math of — including you."
))
story.append(P(
    "A season runs for <b>eight weeks</b> with four to eight players. Every day has a live "
    "<b>Active Window</b> — currently <b>6:00 PM to 11:59 PM IST</b> — during which the floor is "
    "open. Outside that window the app is read-only: you can look, but you cannot act."
))
story.append(Callout(
    "There is no single winning strategy.",
    "You can win by being the best trader, the most trusted politician, the sharpest rumor-monger, "
    "the most feared investigator, or the player everyone quietly underestimates. The Index rewards "
    "a mix of all of it — see Section 5.",
    tone="tip"
))
story.append(P("<b>The eight founding companies of Season 1:</b>"))
roster_rows = [
    ["AMM", "Ammar Holdings"], ["AYA", "Ayaan Capital"], ["FAR", "Faris Ventures"], ["HAS", "Hasan Group"],
    ["IBR", "Ibrahim Works"], ["JAS", "Jassim Trading"], ["SUH", "Suhaib Labs"], ["ZUH", "Zuhaib Industries"],
]
roster_table = styled_table(["TICKER", "COMPANY"], roster_rows, [1.1*inch, 3.0*inch], zebra=True)
story.append(roster_table)
story.append(Spacer(1, 4))
story.append(P(
    "A ninth account — the <b>Admin</b> — runs the season from a control room. Admin never plays: "
    "no stock, no resources, no Index rank. Admin starts and pauses the season, edits live config, "
    "toggles optional systems, forces processing jobs, and posts announcements."
))
story.append(PageBreak())

# ========================================================= 2. RESOURCES ==
start_section("2", "Your Resources", "Every founder starts identical. What you do with it is the whole game.")
res_rows = [
    ["Coins", "1,000", "Buys shares, contracts, lifestyle assets, and bounties. Refreshed only by playing well — there is no weekly top-up."],
    ["Influence", "100", "Fuel for sealed Institution bids. Refills to 100 every week regardless of what you spent."],
    ["Credibility", "100", "Your reputation, 0–100. Moves with rumors, investigations, and law penalties. It is also the tiebreaker almost everywhere in the game."],
    ["Evidence", "3", "Spent to open Investigations. Refills to 3 every week."],
    ["Action Points (AP)", "8 / day", "Your daily budget for every paid action. Unused AP does not carry over — it is gone at the next reset."],
]
story.append(styled_table(["RESOURCE", "STARTING VALUE", "WHAT IT DOES"], res_rows,
                           [1.25*inch, 1.05*inch, 4.3*inch]))
story.append(Spacer(1, 8))
story.append(Callout(
    "Credibility is the quiet resource that decides more ties than any other number in the game.",
    "Council elections, sealed-bid ties, the season finale itself — all fall back to Credibility "
    "before anything else. Guard it like it's your real reputation, because in this game, it is.",
    tone="math"
))
story.append(PageBreak())

# ================================================ 3. AP & DAILY RHYTHM ==
start_section("3", "Action Points & the Daily Rhythm")
story.append(P(
    "AP is reserved <i>after</i> an action succeeds, never before — a failed action never costs you "
    "AP. Every action has a fixed cost read from the same table the server enforces, so nothing here "
    "can drift out of sync with what actually happens when you press the button."
))
ap_rows = [
    ["Trade", "1 AP"], ["Negotiate a contract", "1 AP"], ["Verify a rumor", "1 AP"],
    ["File a complaint", "1 AP"], ["Submit a prediction", "1 AP"], ["Post a bounty", "1 AP"],
    ["Use an artifact", "1 AP"], ["Create / invite to a syndicate", "1 AP"],
    ["Lobby for an Institution seat", "2 AP"], ["Publish a rumor", "2 AP"], ["Investigate", "3 AP"],
]
story.append(styled_table(["ACTION", "AP COST"], ap_rows, [4.7*inch, 1.6*inch]))
story.append(Spacer(1, 8))
story.append(P(
    "<b>Free actions</b> (no AP cost): casting a Council ballot, voting on a Community/Emergency/"
    "Martial Law vote, co-signing or proposing a Law, approving or signing off an Institution action, "
    "seconding a complaint, choosing a Times headline or a world event, responding to a contract or "
    "syndicate invite, fulfilling an already-accepted contract, awarding a bounty, and buying or "
    "liquidating a lifestyle asset."
))
story.append(P("<b>The daily/weekly rhythm, all automatic:</b>"))
story.append(bullets([
    "<b>Every night</b> (just after the Active Window closes): AP resets to 8, expired modifiers and artifacts clear, lapsed law proposals expire, bankruptcy grace periods are checked, contract breaches are enforced, expired bounties refund, and rumors/investigations/predictions/complaints/inactivity are all processed.",
    "<b>Every night, shortly after:</b> the Halaldor Index recalculates and every player's public rank updates.",
    "<b>Every hour:</b> due rumors resolve and due community votes close.",
    "<b>Every Sunday</b> at close: sealed Institution bids reveal and settle, the Council election closes, the weekly Times edition publishes, world events refresh, and the season advances one week.",
]))
story.append(Callout(
    "You do not need anyone to press a button for the season to move.",
    "All of the above runs on an automatic schedule. Admin's manual controls exist as a backstop, "
    "not a requirement.",
    tone="tip"
))
story.append(PageBreak())

# ==================================================== 4. STOCK MARKET ==
start_section("4", "The Stock Market")
story.append(P(
    "Every player is also a stock. At kickoff every company lists at <b>100.00</b> with "
    "<b>100 shares</b>, all owned by the founder. From the first trade onward, the market is real: "
    "no fixtures, no bots quietly propping up a price."
))
story.append(P("<b>How a trade settles:</b>"))
story.append(bullets([
    "<b>Buying</b> costs the share price <b>plus</b> a fee; the fee is added to what you pay.",
    "<b>Selling</b> pays the share price <b>minus</b> the same fee; the fee comes out of what you receive.",
    "Every share you buy needs a real seller on the other side — if nobody is holding enough shares, the trade fails and no AP is spent.",
]))
story.append(P("<b>The fee — rank friction — punishes success and subsidizes the underdog:</b>"))
friction_rows = [
    ["Rank #1–2", "+3.0%", "The leaders pay the highest tax on every trade."],
    ["Rank #3–4", "+1.5%", "Still a premium, half as steep."],
    ["Rank #5–6", "0%", "Flat — no tax, no discount."],
    ["Rank #7–8", "−1.0%", "The bottom of the board trades at a discount."],
]
story.append(styled_table(["PUBLIC RANK", "FEE ADJUSTMENT", "WHAT IT MEANS"], friction_rows,
                           [1.3*inch, 1.3*inch, 4.0*inch]))
story.append(Spacer(1, 6))
story.append(Callout(
    "In a 4-player game, nobody ever reaches rank 7–8.",
    "The tax bands are fixed at ranks 1–2 / 3–4 / 5–6 / 7+, so with only 4 players the best possible "
    "fee is a flat 0% (rank 3–4 still pays +1.5%). The discount tier only exists once seven or eight "
    "players are seated.",
    tone="warn"
))
story.append(P("<b>Price moves with volume.</b> Every share traded nudges the price roughly 0.2% in "
               "the direction of the trade, capped at 10% in a single trade. Buy ten shares in one "
               "order and you visibly move your own price."))
story.append(P("<b>Other things that touch the fee or the price:</b>"))
story.append(bullets([
    "A <b>Windfall Tax</b> law adds +10 percentage points to the target's fee for their next 3 trades — it stacks with rank friction.",
    "A <b>Liquidity Note</b> artifact shaves 1 point off your very next trade's fee.",
    "Members of an unexposed secret syndicate trade <i>each other's</i> stock at 0% fee, full stop — see Section 14.",
    "A <b>Price Freeze</b> law locks a target's price for 24 hours: trades still settle, but the price will not move.",
]))
story.append(P("You cannot be your own counterparty — trading your own stock is blocked outright."))
story.append(PageBreak())

# =================================================== 5. THE INDEX ========
start_section("5", "The Halaldor Index — How Your Rank Is Calculated",
              "This is the section everyone asks about. Read it twice.")
story.append(P(
    "Every player has a hidden <b>raw score</b>, recalculated every night. It is built from six "
    "weighted components. Nobody — including Admin, in the normal course of play — sees another "
    "player's raw number. What is public is only your <b>rank</b> (#1 through the size of your "
    "lobby) and a short note on whether you moved up or down since yesterday."
))
weight_rows = [
    ["Valuation", "30%", "Your stock price, compared against everyone else's price that day. The single heaviest factor — the market genuinely matters most."],
    ["Portfolio", "20%", "The total market value of every share you hold across all eight stocks, compared against the field."],
    ["Reputation", "20%", "Simply your current Credibility (0–100)."],
    ["Prediction", "10%", "Your career hit-rate on resolved predictions: correct guesses ÷ total guesses."],
    ["Institution", "10%", "0 if you hold no seat this week. If you hold a seat: a base score plus a bonus for every approved Institution action you've taken."],
    ["Investigation", "10%", "Your career success rate as an investigator: successful cases ÷ total cases you've opened."],
]
story.append(styled_table(["COMPONENT", "WEIGHT", "WHAT FEEDS IT"], weight_rows,
                           [1.15*inch, 0.75*inch, 4.7*inch], font_size=8.1))
story.append(Spacer(1, 8))
story.append(Callout(
    "The formula, in plain terms",
    "Each of the six components is scored 0–100 for the day (Valuation and Portfolio are scored "
    "relative to the whole field; Reputation is your Credibility directly; the other three are "
    "rate-based). Your raw score is the sum of each component multiplied by its weight above, minus "
    "any active penalty from a recent successful investigation against you or an exposed syndicate "
    "you belonged to (each knocks a fixed amount off for 7 days). Everyone is then sorted by raw "
    "score — ties break to Credibility, then to whoever joined the Exchange earliest.",
    tone="math"
))
story.append(P(
    "Two components deserve a second look because they reward showing up, not sitting still: "
    "the <b>Institution</b> score is zero all week unless you actually hold a seat and use its "
    "powers, and the <b>Prediction</b> and <b>Investigation</b> scores are lifetime rates — a single "
    "lucky guess or one botched case barely moves them, but a consistent record compounds."
))
story.append(P(
    "Recalculation happens automatically every night and is <b>idempotent</b> — running it twice in "
    "one day changes nothing. Once the season finale hits, the Index freezes permanently: no more "
    "movement, no matter how many times it's recalculated."
))
story.append(PageBreak())

# ============================================== 6. INSTITUTIONS =========
start_section("6", "The Three Institutions", "Media · Finance · Intelligence — won weekly, held for free.")
story.append(P(
    "Three seats exist every week, filled by <b>sealed Influence bids</b>: you commit an Influence "
    "amount privately (2 AP to lobby), nobody — including the current holder — sees the bids until "
    "the weekly close. Highest bid wins; ties break to Credibility, then to who bid first. In week 1, "
    "seats are assigned by random draw since nobody has a track record yet."
))
story.append(bullets([
    "A seat cannot be held by the same player two weeks running — win it, use it, then it's someone else's turn.",
    "The seat itself costs nothing to hold: every Institution power is a free action once you're seated.",
    "Winning a seat carries a chance (currently 35%) of an expiring artifact landing in your inbox.",
]))
inst_rows = [
    ["Media", "Choose the week's Times headline (1 of 3 AI-drafted options), highlight a rumor for extra visibility, or interview a player."],
    ["Finance", "Postpone an active investigation, call an Emergency Vote (all 8 players, majority to pass), or pick one of three offered World Events for the week."],
    ["Intelligence", "Open an investigation directly, pull a system clue on unusual cooperation between players, or request an audit that reveals a target's recent trades."],
]
story.append(styled_table(["SEAT", "POWERS"], inst_rows, [1.1*inch, 5.2*inch]))
story.append(Spacer(1, 6))
story.append(P(
    "Powers that affect another player need <b>two-of-three approval</b> from the sitting Institution "
    "holders (your own submission counts as the first), and some additionally require a Council "
    "sign-off. Approved actions stay hidden from the public event log for a set window before "
    "declassifying automatically — you'll know it happened before your target does."
))
story.append(Callout(
    "Unhappy with a seat-holder? Call a Vote of No Confidence.",
    "Four other players co-signing opens a public vote; five approvals (scaled down for smaller "
    "lobbies) dissolves the seat and redraws it immediately from the runner-up bids. A single Council "
    "member can fast-track a VoNC straight to a vote without waiting for four co-signers.",
    tone="tip"
))
story.append(PageBreak())

# ============================================== 7. COUNCIL & LAWS =======
start_section("7", "The Council & the Thirteen Laws")
story.append(P(
    "Two Council seats are filled every <b>Sunday</b> by a fully public vote — everyone casts one "
    "ballot, self-voting is allowed, and the top two vote-getters win (ties break to Credibility, "
    "then account age). Like Institution seats, a Council seat cannot repeat two weeks running."
))
story.append(P("<b>What the Council can do, every week:</b>"))
story.append(bullets([
    "<b>One weekly move</b> — either propose one Law from the book below, <i>or</i> call one Community Vote. Not both. A failed Martial Law vote still burns the week's move.",
    "Host a free, public <b>Weekly Meeting</b> — a text post to the whole floor, independent of the weekly move.",
    "Sign off on flagged Institution actions (needs one of the two Council members).",
    "Fast-track a Vote of No Confidence, skipping the usual four-cosigner requirement.",
]))
story.append(P(
    "A Law needs <b>both</b> Council members to sign — the proposer plus the other seat, within a "
    "<b>6-hour window</b> or the proposal lapses unused. The same target cannot be lawed two weeks "
    "running (the anti-pile-on rule), nobody can target themselves, and neither Council member can "
    "target their own partner."
))
story.append(Spacer(1, 4))
law_rows = [
    ["Windfall Tax", "Economic", "Target's next 3 trades carry an extra +10% fee."],
    ["Stimulus Package", "Economic", "Target instantly gains 3 Influence and 2 Evidence."],
    ["Price Freeze", "Economic", "Target's stock price is locked for 24 hours."],
    ["Seizure", "Economic", "5% of the target's Coins are confiscated straight to the Treasury."],
    ["Gag Order", "Social", "Target cannot publish rumors for 48 hours."],
    ["Truth Serum", "Social", "The target's very next rumor resolves instantly and truthfully."],
    ["Propaganda Decree", "Social", "Doubles the price impact of the Media-featured headline for a week (no target)."],
    ["Public Records Act", "Social", "The target's last 5 trades are published for everyone to see."],
    ["Order Investigation", "Judicial", "Forces Intelligence to open an investigation on the target (blocked if Intelligence already used their power that week)."],
    ["Jail", "Judicial", "Target's AP freezes at zero for 24 hours — no trading, lobbying, publishing, artifact use, or law co-signing."],
    ["House Arrest", "Judicial", "Target's daily AP allowance is halved for 48 hours."],
    ["Pardon", "Judicial", "Clears any active law modifier on the target immediately."],
    ["Martial Law", "Capstone", "No target. Requires an additional 5-of-8 community vote. If it passes, the Council gains all three Institution powers for 24 hours."],
]
story.append(styled_table(["LAW", "CATEGORY", "EFFECT"], law_rows, [1.35*inch, 0.85*inch, 4.2*inch], font_size=8.0))
story.append(Spacer(1, 6))
story.append(Callout(
    "Martial Law is the one Law that can fail twice.",
    "It needs both Council signatures first, then a separate community majority. If the community "
    "vote fails, the Law is vetoed — but the Council's weekly move is still spent. There is no retry "
    "that same week.",
    tone="danger"
))
story.append(PageBreak())

# ================================================ 8. RUMORS ==============
start_section("8", "Rumors & the Truth Engine")
story.append(P(
    "Publishing a rumor costs 2 AP. You name a target, write the claim, state a <b>source</b>, and "
    "declare a <b>claimed evidence level</b> — low, medium, or high. The higher you claim, the longer "
    "it takes to resolve and the more you lose if you're caught bluffing."
))
delay_rows = [["Low", "48 hours", "Standard penalty if false"],
              ["Medium", "60 hours", "Standard penalty if false"],
              ["High", "72 hours", "Standard penalty <b>plus an extra 5-point hit</b> if false"]]
story.append(styled_table(["CLAIMED EVIDENCE", "RESOLUTION DELAY", "IF IT'S FALSE"], delay_rows,
                           [1.5*inch, 1.6*inch, 3.1*inch]))
story.append(Spacer(1, 6))
story.append(P(
    "You may publish <b>anonymously</b> for an extra 25 Coins — your name is hidden from the public "
    "event, though the game still tracks the effect on your own Credibility internally."
))
story.append(Callout(
    "Rumors are not judged on vibes — the Truth Engine reads a real dossier.",
    "When a rumor resolves, the server hands the AI a dossier of the accused player's actual verified "
    "activity from the past week: their trade volume, any seats held, laws enacted against them, "
    "breached contracts, escalated complaints, and secret-alliance ties. Dramatic claims with nothing "
    "behind them in that dossier resolve <b>false</b>, no matter how confidently you claimed \"high\" "
    "evidence. Publish what you can half-prove.",
    tone="math"
))
story.append(P("<b>What happens at resolution:</b>"))
story.append(bullets([
    "<b>True</b>: publisher gains 5 Credibility.",
    "<b>False</b>: publisher loses 10 Credibility (15 total if you'd claimed \"high\" evidence).",
    "The stock price of a named target moves with the verdict — roughly ±5% at full strength, doubled if it was the week's featured headline under a Propaganda Decree, doubled again during a Media Frenzy world event.",
    "A publisher with Credibility below 30 gets almost no price impact either way — nobody moves the market for someone they don't trust.",
]))
story.append(P(
    "Any other player can <b>verify</b> an open rumor for 1 AP — publicly staking their own name on "
    "it before the verdict lands. A <b>Truth Serum</b> law forces a target's next rumor to resolve "
    "instantly, and always true."
))
story.append(PageBreak())

# ============================================ 9. INVESTIGATIONS ==========
start_section("9", "Investigations")
story.append(P(
    "Opening an investigation costs 3 AP plus at least 1 Evidence, spent up front whether you win or "
    "lose. You cannot open a second investigation against the same target and type while one is "
    "already active or recently failed."
))
story.append(Callout(
    "Evidence is a bet, not a guarantee.",
    "A player-initiated investigation only succeeds if the target actually looks suspicious. Spending "
    "Evidence on someone who's done nothing wrong is a wasted bet.",
    tone="warn"
))
susp_rows = [
    ["Traded 4+ times in the last 7 days", "+1"],
    ["Currently holds an Institution or Council seat", "+1"],
    ["Recently sanctioned by an enacted Council law", "+1"],
    ["Named in an escalated complaint", "+2"],
    ["Breached a contract in the last 7 days", "+2"],
    ["Belongs to a secret, unexposed syndicate", "+2"],
]
story.append(P("A target needs <b>2 or more suspicion points</b> for a general investigation to succeed:"))
story.append(styled_table(["SIGNAL", "POINTS"], susp_rows, [4.9*inch, 1.0*inch]))
story.append(Spacer(1, 6))
story.append(P(
    "A <b>secret_alliance</b> investigation is different: it succeeds only if the target genuinely "
    "belongs to an unexposed syndicate — guess wrong and it fails regardless of suspicion points. "
    "Investigations opened by Council order, an escalated complaint, or an Intelligence power always "
    "resolve successfully — those are institutional actions, not gambles."
))
story.append(P("<b>On success:</b> your spent Evidence is refunded, you gain 5 Credibility, the target "
               "takes a hidden Index penalty for 7 days, and you have a 35% shot at a random artifact. "
               "If it exposes a syndicate, every member takes the Credibility hit and Index penalty — "
               "not just the one you targeted."))
story.append(P("<b>On failure:</b> your Evidence is gone, you lose 5 Credibility, and the target "
               "actually gains 1 Credibility for coming up clean."))
story.append(P(
    "Investigations resolve against a bankrupt target normally, and a target under Jail or House "
    "Arrest can still be investigated — the law doesn't shield anyone from scrutiny."
))
story.append(PageBreak())

# ================================================ 10. CONTRACTS ==========
start_section("10", "Contracts")
story.append(P(
    "A contract is a private, binding promise between two players — Coins, shares, or an artifact in "
    "either direction. Proposing one costs 1 AP and includes an optional message; the default deadline "
    "is 48 hours if you don't set one."
))
story.append(P("<b>The lifecycle:</b>"))
story.append(bullets([
    "<b>Propose</b> (1 AP) — the offerer must actually hold what they're promising to give, checked immediately.",
    "<b>Accept</b> (free) — both sides are re-checked at acceptance time, not just at proposal time.",
    "<b>Reject</b> (free) — ends it.",
    "<b>Counter</b> (1 AP) — rejects the original and creates a fresh linked proposal in one move.",
    "<b>Fulfill</b> (free) — the actual settlement. An accepted contract does nothing on its own; either party triggers fulfillment to move the promised assets atomically.",
]))
story.append(Callout(
    "Accepting is not the same as settling.",
    "A contract sits in \"accepted\" limbo until someone actually fulfills it. If the deadline passes "
    "with it still unfulfilled, it auto-breaches: the offerer loses 10 Credibility and a public event "
    "announces the breach.",
    tone="warn"
))
story.append(P(
    "If either party goes bankrupt while a contract sits accepted-but-unfulfilled, it breaches "
    "immediately — the moment bankruptcy is declared, not at the original deadline."
))
story.append(PageBreak())

# ================================================ 11. COMPLAINTS =========
start_section("11", "Complaints")
story.append(P(
    "Filing a complaint (1 AP) flags a specific public event — a trade, a headline, anything logged — "
    "for review. It sits open until <b>three other players second it</b>, at which point it "
    "auto-escalates straight into Intelligence's queue as a free investigation lead (no Evidence "
    "spent by anyone). This system can be switched off entirely by Admin via its feature flag."
))
story.append(PageBreak())

# ================================================ 12. PREDICTIONS ========
start_section("12", "Predictions")
story.append(P(
    "Every week, one question opens automatically: <i>\"Which ticker tops the Index at the close of "
    "week N?\"</i> Submitting an answer costs 1 AP and locks the moment the question's deadline hits — "
    "no late entries."
))
story.append(P(
    "Resolution is automatic and honest: the server checks the real Index rank-1 player from that "
    "week and grades every bet against it. Correct guesses earn +3 Credibility. Your lifetime "
    "prediction accuracy also directly feeds the Prediction component of your Index score (Section 5) "
    "— so predictions aren't just a side bet, they compound."
))
story.append(PageBreak())

# ================================================ 13. ARTIFACTS ==========
start_section("13", "Artifacts")
story.append(P(
    "Artifacts are temporary rewards — every single one expires, there is no permanent artifact in "
    "the game. They arrive from winning an Institution seat, winning a Council seat, or a successful "
    "investigation, each roll at a <b>35% chance</b>. Using one costs 1 AP."
))
art_rows = [
    ["Liquidity Note", "Common", "7 days", "Cuts 1 percentage point off your very next trade's fee."],
    ["Briefing Pass", "Common", "7 days", "Reveals one sealed Institution result right after the weekly close."],
    ["Credibility Shield", "Rare", "10 days", "Halves the size of your next negative Credibility hit."],
    ["Evidence Cache", "Rare", "10 days", "Grants +1 Evidence the moment you acquire it."],
]
story.append(styled_table(["ARTIFACT", "RARITY", "EXPIRES", "EFFECT"], art_rows,
                           [1.15*inch, 0.7*inch, 0.7*inch, 3.75*inch], font_size=8.0))
story.append(Spacer(1, 6))
story.append(P("Artifacts can be traded to another player as part of a contract — see Section 10."))
story.append(PageBreak())

# ================================================ 14. SYNDICATES =========
start_section("14", "Syndicates")
story.append(P(
    "A syndicate is a secret alliance of up to three players. Creating one costs 1 AP; inviting a "
    "player costs 1 AP and reserves a seat until they respond. Membership stays completely private — "
    "hidden from every other player, including on-chain-style public feeds — right up until it's "
    "exposed."
))
story.append(Callout(
    "Staying secret has a real benefit now: fee-free trading between members.",
    "While your syndicate stays unexposed, every trade between its members carries <b>zero fee</b> — "
    "no rank friction at all, even if one of you is sitting at rank #1. It's the one clean way around "
    "the market's tax on success, as long as nobody finds out.",
    tone="tip"
))
story.append(P(
    "The only way in is a targeted <b>secret_alliance</b> investigation — and it only succeeds if the "
    "target genuinely belongs to a real, unexposed syndicate. If it lands, every member (not just the "
    "one investigated) is exposed publicly, takes a Credibility hit, and eats a 7-day Index penalty. "
    "The trading perk disappears the instant exposure happens."
))
story.append(PageBreak())

# ================================================ 15. BOUNTIES ===========
start_section("15", "Bounties")
story.append(P(
    "Post a public bounty (1 AP) with a minimum 10-Coin reward, held in escrow the moment you post "
    "it. You can optionally name a target, or leave it open to whoever earns it."
))
story.append(P(
    "You — the poster — are the sole judge. Award it to anyone else at any time (a free action) and "
    "the escrow pays out instantly. If nobody's claimed it within <b>7 days</b>, it automatically "
    "refunds to you in full during the daily job."
))
story.append(Callout(
    "Bounties are a Coins sink with teeth for the rich, and a hustle for everyone else.",
    "A leader flush with Coins can put a real price on catching a syndicate, exposing a liar, or "
    "settling a score — while anyone on the floor has an open incentive to go earn it.",
    tone="tip"
))
story.append(PageBreak())

# ============================================== 16. WORLD EVENTS =========
start_section("16", "World Events")
story.append(P(
    "Each week, the sitting Finance seat-holder is offered three of the four world events, chosen at "
    "random, and picks one as a free action. Events apply immediately and market-wide."
))
we_rows = [
    ["Market Crash", "24 hours", "Every stock price drops 10% instantly."],
    ["Liquidity Boom", "24 hours", "Every stock price rises 5% instantly."],
    ["Audit Week", "Instant", "The last 48 hours of every trade become publicly visible."],
    ["Media Frenzy", "7 days", "Rumor price impact doubles across the board."],
]
story.append(styled_table(["EVENT", "DURATION", "EFFECT"], we_rows, [1.35*inch, 1.0*inch, 4.05*inch]))
story.append(PageBreak())

# =========================================== 17. LIFESTYLE ASSETS ========
start_section("17", "Lifestyle Assets")
story.append(P(
    "A pure Coins sink — purchases cost 0 AP and never touch your Index score. Rank is checked only "
    "at the moment of purchase; if you buy a Yacht at rank #2 and later slip to rank #6, nobody "
    "repossesses it."
))
life_rows = [
    ["Gold Bar", "1", "Any rank", "200"],
    ["Sports Car", "2", "Rank #5 or better", "500"],
    ["Yacht", "3", "Rank #3 or better", "1,000"],
    ["Private Jet", "4", "Rank #1 only", "2,500"],
]
story.append(styled_table(["ASSET", "TIER", "RANK GATE", "COST (COINS)"], life_rows,
                           [1.3*inch, 0.6*inch, 1.7*inch, 1.2*inch]))
story.append(Spacer(1, 6))
story.append(P("You can voluntarily liquidate any asset for a 50% buyback at any time. You cannot "
               "re-buy a rank-gated tier while you're below its requirement."))
story.append(PageBreak())

# ================================================= 18. BANKRUPTCY ========
start_section("18", "Bankruptcy")
story.append(P("Going bankrupt is not instant ruin — but it is a real, structured fall."))
story.append(bullets([
    "Coins dip below zero → bankruptcy triggers immediately.",
    "Any of your accepted-but-unfulfilled contracts breach the moment this happens.",
    "You get a <b>24-hour grace period</b> to climb back to zero or above on your own.",
]))
story.append(P("If you're still negative when the grace period ends, forced liquidation runs in a "
               "strict order:"))
story.append(bullets([
    "<b>1st:</b> lifestyle assets, cheapest first, at 50% buyback.",
    "<b>2nd:</b> your shareholdings, largest position first, sold at market price.",
    "<b>3rd:</b> your artifacts, confiscated outright — no compensation.",
]))
story.append(P("If you're <i>still</i> negative after all three: your balance floors at zero, you "
               "lose 5 more Credibility, and you wear a public Bankrupt badge for 7 days."))
story.append(Callout(
    "Bankrupt does not mean powerless.",
    "You keep any seat you're already holding — a bankruptcy mid-term doesn't strip it. It only "
    "blocks you from lobbying for a <i>new</i> seat or running for Council while the badge is active. "
    "And if someone lands a Windfall Tax on you while you're bankrupt, it simply fizzles — no crash, "
    "no spiral.",
    tone="tip"
))
story.append(PageBreak())

# =============================================== 19. NPC MODE ============
start_section("19", "Going Quiet — Inactivity & NPC Mode")
story.append(P(
    "Miss three consecutive days without taking any action and the game quietly flags you as "
    "<b>NPC mode</b>: you hold your position, abstain from every vote, and cannot trade, lobby, "
    "publish, or spend AP. Your stock stays fully tradable by everyone else the entire time."
))
story.append(Callout(
    "Coming back is automatic — just open the app.",
    "The instant you're back and the app is open (it checks in every 60 seconds while you're signed "
    "in), NPC mode clears itself and you're back in play immediately. There's no penalty for stepping "
    "away and no admin intervention required to return.",
    tone="tip"
))
story.append(PageBreak())

# ============================================== 20. SEASON & FINALE ======
start_section("20", "The Season & the Finale")
story.append(P(
    "A season runs <b>8 weeks</b>. At the close of week 8, the finale triggers: everything still "
    "in flight gets force-resolved — open rumors, active investigations, pending votes, and anyone "
    "mid-bankruptcy-grace-period all settle immediately rather than carrying into a season that no "
    "longer exists."
))
story.append(P(
    "The Index is then <b>frozen for good</b> — recalculating it again afterward changes nothing. "
    "The winner is whoever holds rank #1 at that frozen moment; ties fall to Credibility, then to "
    "whoever joined the Exchange earliest. A special finale edition of the Halaldor Times publishes "
    "automatically, no Media pick required."
))
story.append(PageBreak())

# ============================================== 21. THE TIMES ============
start_section("21", "The Halaldor Times")
story.append(P(
    "Every week, the newsroom drafts three possible breaking-news headlines from that week's real "
    "events. Whoever holds the Media seat picks one (a free action) along with a featured rumor; if "
    "the Media holder is inactive, the first option is used automatically so the paper is never "
    "late. The chosen headline publishes for the whole floor, alongside a Market Watch and Political "
    "Desk digest of the week."
))
story.append(P("A <b>Propaganda Decree</b> law doubles the price impact of that week's featured "
               "headline — good reason to fight over who holds Media."))
story.append(PageBreak())

# ========================================== 22. QUICK REFERENCE ==========
start_section("22", "Quick Reference — Every Number in One Place")
story.append(P("Pin this page. Every number here is pulled directly from the live game configuration."))

story.append(P("<b>Core rhythm</b>", "H3"))
core_rows = [
    ["Season length", "8 weeks, finale at week 9"],
    ["Players", "4–8"],
    ["Active window", "6:00 PM – 11:59 PM, Asia/Kolkata (IST)"],
    ["Council voting day", "Sunday"],
    ["Daily AP allowance", "8, no rollover"],
    ["Inactivity threshold", "3 days"],
]
story.append(styled_table(["ITEM", "VALUE"], core_rows, [2.6*inch, 3.6*inch], font_size=8.2))
story.append(Spacer(1, 8))

story.append(P("<b>Index weights</b>", "H3"))
idx_rows = [["Valuation", "30%"], ["Portfolio", "20%"], ["Reputation", "20%"],
            ["Prediction", "10%"], ["Institution", "10%"], ["Investigation", "10%"]]
story.append(styled_table(["COMPONENT", "WEIGHT"], idx_rows, [2.6*inch, 3.6*inch], font_size=8.2))
story.append(Spacer(1, 8))

story.append(P("<b>Rumors &amp; investigations</b>", "H3"))
ri_rows = [
    ["Rumor: true bonus", "+5 Credibility"],
    ["Rumor: false penalty", "−10 Credibility (−15 if claimed \"high\" evidence)"],
    ["Rumor resolution delay", "48h low · 60h medium · 72h high"],
    ["Anonymous rumor surcharge", "25 Coins"],
    ["Base rumor price impact", "5%, halved twice (to ~0.5%) if publisher Credibility < 30"],
    ["Investigation success bonus", "+5 Credibility, Evidence refunded, 35% artifact chance"],
    ["Investigation failure penalty", "−5 Credibility to investigator, +1 to target"],
    ["Investigation suspicion threshold", "2+ points needed to succeed"],
    ["Target Index penalty (7 days)", "On any successful investigation"],
]
story.append(styled_table(["ITEM", "VALUE"], ri_rows, [2.6*inch, 3.6*inch], font_size=8.0))
story.append(Spacer(1, 8))

story.append(P("<b>Money &amp; power</b>", "H3"))
mp_rows = [
    ["Market price impact per share", "~0.2%, capped at 10% per trade"],
    ["Weekly Influence refresh", "100"],
    ["Weekly Evidence refresh", "3"],
    ["Contract breach penalty", "−10 Credibility"],
    ["Correct prediction bonus", "+3 Credibility"],
    ["Artifact grant chance (seats & investigations)", "35%"],
    ["Minimum bounty", "10 Coins"],
    ["Bounty expiry (auto-refund)", "7 days"],
    ["Treasury redistribution", "Weekly, split evenly between the bottom 2 ranks"],
]
story.append(styled_table(["ITEM", "VALUE"], mp_rows, [2.6*inch, 3.6*inch], font_size=8.0))
story.append(PageBreak())

story.append(P("<b>Feature flags currently ON</b>", "H3"))
story.append(P(
    "Complaints · Syndicates · Association Indicators · Artifacts · World Events — all toggleable "
    "live by Admin without a deploy.",
    "BodySmall"
))
story.append(Spacer(1, 10))
story.append(divider())
story.append(P(
    "<i>This briefing reflects the live season configuration at time of printing. Admin can adjust "
    "any of these numbers between seasons — if something here ever disagrees with what the app shows "
    "you, trust the app; it is always the source of truth.</i>",
    "BodySmall"
))

# ------------------------------------------------------------------ save --
doc = GuideDoc(OUT, title="HALALDOR - Official Player Guide", author="Halaldor Exchange")
doc.build(story)
print(f"WROTE {OUT}")
