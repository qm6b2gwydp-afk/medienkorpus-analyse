const {
  Document, Packer, Paragraph, TextRun, Table, TableRow, TableCell,
  ImageRun, HeadingLevel, AlignmentType, BorderStyle, WidthType,
  ShadingType, PageNumber, PageBreak, LevelFormat
} = require('docx');
const fs = require('fs');
const path = require('path');

// ── Hilfsfunktionen ──────────────────────────────────────────
const border = { style: BorderStyle.SINGLE, size: 1, color: "CCCCCC" };
const borders = { top: border, bottom: border, left: border, right: border };

function h1(text) {
  return new Paragraph({
    heading: HeadingLevel.HEADING_1,
    children: [new TextRun({ text, bold: true, size: 32, font: "Arial" })]
  });
}

function h2(text) {
  return new Paragraph({
    heading: HeadingLevel.HEADING_2,
    children: [new TextRun({ text, bold: true, size: 28, font: "Arial" })]
  });
}

function para(text, options = {}) {
  return new Paragraph({
    spacing: { after: 160 },
    children: [new TextRun({ text, font: "Arial", size: 22, ...options })]
  });
}

function spacer() {
  return new Paragraph({ children: [new TextRun("")], spacing: { after: 160 } });
}

function divider() {
  return new Paragraph({
    border: { bottom: { style: BorderStyle.SINGLE, size: 4, color: "2E75B6", space: 1 } },
    spacing: { after: 200 },
    children: [new TextRun("")]
  });
}

function tableRow(cells, isHeader = false) {
  return new TableRow({
    tableHeader: isHeader,
    children: cells.map((text, i) => new TableCell({
      borders,
      width: { size: Math.floor(9026 / cells.length), type: WidthType.DXA },
      shading: isHeader
        ? { fill: "2E75B6", type: ShadingType.CLEAR }
        : (i % 2 === 0 ? { fill: "F5F5F5", type: ShadingType.CLEAR } : { fill: "FFFFFF", type: ShadingType.CLEAR }),
      margins: { top: 80, bottom: 80, left: 120, right: 120 },
      children: [new Paragraph({
        children: [new TextRun({
          text: String(text),
          font: "Arial",
          size: 20,
          bold: isHeader,
          color: isHeader ? "FFFFFF" : "000000"
        })]
      })]
    }))
  });
}

function insertImage(plotPath, widthEMU = 6096000, heightEMU = 3048000) {
  if (!fs.existsSync(plotPath)) {
    return para(`[Plot nicht gefunden: ${plotPath}]`, { color: "999999" });
  }
  const imageData = fs.readFileSync(plotPath);
  return new Paragraph({
    spacing: { before: 200, after: 200 },
    alignment: AlignmentType.CENTER,
    children: [new ImageRun({
      data: imageData,
      transformation: { width: widthEMU / 9144, height: heightEMU / 9144 },
      type: "png"
    })]
  });
}

// ── Plots laden ──────────────────────────────────────────────
const plotDir = "/home/claude/plots/";

// ── Dokument erstellen ───────────────────────────────────────
const doc = new Document({
  styles: {
    default: {
      document: { run: { font: "Arial", size: 22 } }
    },
    paragraphStyles: [
      {
        id: "Heading1", name: "Heading 1", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { size: 36, bold: true, font: "Arial", color: "2E75B6" },
        paragraph: { spacing: { before: 400, after: 200 }, outlineLevel: 0 }
      },
      {
        id: "Heading2", name: "Heading 2", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { size: 28, bold: true, font: "Arial", color: "2E75B6" },
        paragraph: { spacing: { before: 300, after: 160 }, outlineLevel: 1 }
      }
    ]
  },
  sections: [{
    properties: {
      page: {
        size: { width: 11906, height: 16838 },
        margin: { top: 1440, right: 1440, bottom: 1440, left: 1440 }
      }
    },
    children: [

      // ── TITELSEITE ─────────────────────────────────────────
      new Paragraph({
        alignment: AlignmentType.CENTER,
        spacing: { before: 1440, after: 400 },
        children: [new TextRun({ text: "Medienkorpus-Analyse", bold: true, size: 52, font: "Arial", color: "2E75B6" })]
      }),
      new Paragraph({
        alignment: AlignmentType.CENTER,
        spacing: { after: 200 },
        children: [new TextRun({ text: "Sentiment & Konnotationsanalyse österreichischer Medien", size: 28, font: "Arial", color: "666666" })]
      }),
      new Paragraph({
        alignment: AlignmentType.CENTER,
        spacing: { after: 200 },
        children: [new TextRun({ text: "2014 – 2024", size: 24, font: "Arial", color: "666666" })]
      }),
      divider(),
      spacer(),

      // ── 1. DATENSATZ-ÜBERBLICK ─────────────────────────────
      h1("1. Datensatz-Überblick"),
      para("Der analysierte Medienkorpus umfasst Textsegmente aus österreichischen Nachrichtenmedien im Zeitraum 2014 bis 2024. Die Analyse wurde mittels GPT-4o-mini (OpenAI) durchgeführt. Jeder Text wurde hinsichtlich Sentiment (positiv / negativ / neutral) sowie einer qualitativen Begründung (Rationale) klassifiziert."),
      spacer(),

      new Table({
        width: { size: 9026, type: WidthType.DXA },
        columnWidths: [4513, 4513],
        rows: [
          tableRow(["Kennzahl", "Wert"], true),
          tableRow(["Gesamte Texte im Korpus", "41.182"]),
          tableRow(["Erfolgreich analysiert", "32.753"]),
          tableRow(["API-Fehler (nicht analysiert)", "3.060"]),
          tableRow(["Analysezeitraum", "2014 – 2024"]),
          tableRow(["Anzahl Medienquellen", "68"]),
          tableRow(["Verwendetes Modell", "GPT-4o-mini"]),
        ]
      }),
      spacer(),

      insertImage(plotDir + "plot1_ueberblick.png", 5760000, 2880000),
      para("Abbildung 1: Gesamtverteilung der Sentiment-Kategorien im Korpus.", { color: "666666", italics: true }),
      spacer(),

      // ── 2. ALLGEMEINE KONNOTATION ──────────────────────────
      new Paragraph({ children: [new PageBreak()] }),
      h1("2. Allgemeine Konnotation"),
      h2("2.1 Sentiment-Verteilung nach Jahr"),
      para("Die Sentiment-Verteilung zeigt die relative Häufigkeit positiver, negativer und neutraler Berichterstattung pro Erscheinungsjahr. Neutrales Sentiment dominiert in den meisten Jahren, gefolgt von negativer Berichterstattung. Positive Berichterstattung bleibt durchgehend die kleinste Kategorie."),
      spacer(),
      insertImage(plotDir + "plot2_sentiment_jahr.png", 6480000, 3240000),
      para("Abbildung 2: Prozentualer Anteil der Sentiment-Kategorien je Jahr (2014–2024).", { color: "666666", italics: true }),
      spacer(),

      h2("2.2 Trend der Negativität"),
      para("Der folgende Plot zeigt den Anteil negativer Berichterstattung über den gesamten Analysezeitraum mit 95%-Konfidenzintervall. Ein Anstieg der Negativität ist insbesondere ab 2019 erkennbar, was mit globalen Ereignissen wie der COVID-19-Pandemie und der Klimadebatte in Zusammenhang stehen könnte."),
      spacer(),
      insertImage(plotDir + "plot3_negativitaet_trend.png", 6480000, 3240000),
      para("Abbildung 3: Trend des Negativitätsanteils 2014–2024 mit 95%-Konfidenzintervall.", { color: "666666", italics: true }),
      spacer(),

      h2("2.3 Sentiment nach Medienquelle"),
      para("Die Sentimentverteilung variiert deutlich zwischen den einzelnen Medienquellen. Die folgende Abbildung zeigt die Top-10-Quellen nach Anzahl der analysierten Texte."),
      spacer(),
      insertImage(plotDir + "plot4_quellen.png", 6480000, 3888000),
      para("Abbildung 4: Sentiment-Verteilung der zehn häufigsten Medienquellen.", { color: "666666", italics: true }),
      spacer(),

      // ── 3. SCHLAGWÖRTER ────────────────────────────────────
      new Paragraph({ children: [new PageBreak()] }),
      h1("3. Schlagwortanalyse"),
      para("Untersucht wurden fünf zentrale Schlagwörter aus dem Bereich Klimadiskurs: Klimakleber, Greta Thunberg, Klimawandel, Fridays for Future sowie Letzte Generation. Die Textsegmente wurden auf das Vorkommen dieser Begriffe durchsucht und anschließend nach Jahr und Sentiment ausgewertet."),
      spacer(),

      h2("3.1 Häufigkeit der Schlagwörter im Zeitverlauf"),
      para("Der folgende Plot zeigt wie häufig jedes Schlagwort pro Jahr in den analysierten Texten vorkommt. Klare Peaks lassen sich mit medialen Ereignissen korrelieren, etwa der Entstehung der Letzten Generation (2021) oder dem globalen Aufstieg von Fridays for Future (2019)."),
      spacer(),
      insertImage(plotDir + "plot5_schlagwoerter_verlauf.png", 6912000, 3456000),
      para("Abbildung 5: Absolute Häufigkeit der Schlagwörter pro Jahr.", { color: "666666", italics: true }),
      spacer(),

      h2("3.2 Sentiment je Schlagwort"),
      para("Die Gegenüberstellung des Sentiments je Schlagwort zeigt, welche Begriffe überwiegend in negativem, neutralem oder positivem Kontext verwendet werden. Aktivistische Begriffe wie Klimakleber und Letzte Generation tendieren zu negativerer Berichterstattung als der allgemeinere Begriff Klimawandel."),
      spacer(),
      insertImage(plotDir + "plot6_schlagwoerter_sentiment.png", 6480000, 3240000),
      para("Abbildung 6: Sentiment-Verteilung je Schlagwort (kumuliert über alle Jahre).", { color: "666666", italics: true }),
      spacer(),

      // ── ABSCHLUSS ──────────────────────────────────────────
      new Paragraph({ children: [new PageBreak()] }),
      h1("4. Zusammenfassung"),
      para("Die Analyse des österreichischen Medienkorpus (2014–2024) zeigt folgende zentrale Befunde:"),
      spacer(),

      new Table({
        width: { size: 9026, type: WidthType.DXA },
        columnWidths: [2500, 6526],
        rows: [
          tableRow(["Befund", "Beschreibung"], true),
          tableRow(["Dominantes Sentiment", "Neutral, gefolgt von negativ – positive Berichterstattung ist die Ausnahme"]),
          tableRow(["Zeitlicher Trend", "Negativität steigt ab 2019 erkennbar an"]),
          tableRow(["Medienunterschiede", "Deutliche Varianz zwischen Boulevard- und Qualitätsmedien"]),
          tableRow(["Klimakleber", "Überwiegend negative Konnotation"]),
          tableRow(["Greta Thunberg", "Peak 2019, danach rückläufig"]),
          tableRow(["Klimawandel", "Dauerpräsenz, zunehmend negativer Rahmen"]),
          tableRow(["Fridays for Future", "Peak 2019–2020"]),
          tableRow(["Letzte Generation", "Ab 2022 stark präsent, mehrheitlich negativ konnotiert"]),
        ]
      }),
      spacer(),
      spacer(),
      divider(),
      new Paragraph({
        alignment: AlignmentType.CENTER,
        children: [new TextRun({ text: "Automatisch generierter Report | Medienkorpus-Analyse Masterarbeit", size: 18, font: "Arial", color: "999999" })]
      }),
    ]
  }]
});

Packer.toBuffer(doc).then(buffer => {
  fs.writeFileSync("/home/claude/Medienkorpus_Report.docx", buffer);
  console.log("✓ Word-Dokument erstellt: Medienkorpus_Report.docx");
});
