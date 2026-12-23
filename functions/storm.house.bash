#!/usr/bin/env bash

## #1=bat & #2=hybrid -> pv=#1 & bat=#1, ansonsten was definiert wurde
## #1=meter & #2=inverter -> meter=#1, ansonsten was definiert wurde

## Generate/copy openHAB config for a PV inverter
##
## valid arguments:
## #1 = pv | bat | meter
## #2 = device type #1=pv:    e3dc | fronius | huawei | kostal | senec | sma | solaredge | solax | sungrow (default) | victron | custom
##                  #1=bat:   hybrid (default) |
##                            e3dc | fronius | huawei | kostal | senec | sma | solaredge | solax | sungrow | victron | custom
##                  #1=meter: inverter (default) | sma | smashm | custom
## #3 = device ip
## #4 = modbus ID of device
## #5 (optional when #2/#3 = "bat hybrid|meter|inverter"): inverter (see #1=pv)
## #5 (optional) cardinal number of inverter
## #5 (optional) Modbus ID of logger
## #6 (optional when #1 = "pv"): user name to access inverter
## #7 (optional when #1 = "pv"): password to access inverter
##
##    setup_pv_config(String element,String device type,String device IP,Number modbus ID,Number inverter number)
##
setup_pv_config() {
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"
  local inverterPNG="${OPENHAB_CONF:-/etc/openhab}/icons/classic/inverter.png"
  local srcfile
  local destfile
  local device
  local default
  local ip
  local mbid
  local model
  local muser
  local mpass
  local serial
  local workfile


  if [[ -n "$UNATTENDED" ]]; then
    echo -n "$(timestamp) [storm.house] PV ${1} installation... "
    if [[ -z "${2:-$invertertype}" ]]; then echo "SKIPPED (no device defined)"; return 1; fi
  fi

  for configdomain in things items rules; do
    device="${1:-pv}"
    # shellcheck disable=SC2154
    case "${device}" in
      pv) default=${2:-$invertertype}; ip=${3:-inverterip}; mbid=${4:-${invertermodbusid}}; muser=${6:-}; mpass=${7:-};
	  if [[ ${default} == "sofarsolar" ]]; then model=${4:-${pvmodel}}; serial=${5:-${pvserial}}; fi
	  ;;
      bat) default=${batterytype}; ip=${3:-batteryip}; mbid=${4:-${batterymodbusid}}; authToken=${6:-${batteryauthtoken}};;
      meter) default=${metertype}; ip=${3:-meterip}; mbid=${4:-${metermodbusid}}; serial=${6:-${meterserial}}; muser=${7:-${meteruserid}}; mpass=${8:-${meterpassid}};;
    esac


    file="${2:-${default}}"
    if [[ "${device}" == "bat" && "${2:-$batterytype}" == "hybrid" ]]; then
        file="inv/${5:-${2:-$invertertype}}"
    fi
    if [[ "${device}" == "meter" ]]; then
      if [[ "${2:-${metertype}}" == "inverter" ]]; then
        file="inv/${5:-${2:-$invertertype}}"
      fi
    fi

    srcfile="${OPENHAB_CONF:-/etc/openhab}/${configdomain}/STORE/${device}/${file:-${default}}.${configdomain}"
    if [[ ${2:-${default}} == "custom" ]] && [[ ! -f ${srcfile} ]]; then
      srcfile="${srcfile}-template"
    fi
    destfile="${OPENHAB_CONF:-/etc/openhab}/${configdomain}/${device}.${configdomain}"

    # Zieldatei erst in einer Arbeitskopie erzeugen und nur ersetzen, wenn sich der Inhalt ändert:
    # jedes Neuschreiben einer .items/.things/.rules-Datei lässt openHAB neu laden (bei .items alle Regeln, inkl. "System started")
    if [[ -f ${srcfile} ]]; then
      workfile="$(mktemp "${destfile}.XXXXXX.tmp")"
      if [[ ${2:-${default}} == "custom" ]] && [[ -f ${destfile} ]]; then
        cp -p "${destfile}" "${workfile}"	# custom: vorhandene (vom Benutzer angepasste) Datei beibehalten
      else
        cp -p "${srcfile}" "${workfile}"
      fi

      if [[ "${device}" == "pv" && "${2:-$invertertype}" == "huaweilogger" ]]; then
        # %HUAWEI1 bzw. 2 = 51000 + 25 * (MBID - 1) + 5 bzw 9 berechnen
        Erzeugung=$((51000 + 25 * (mbid - 1) + 5))
        PVStatus=$((Erzeugung + 4))
        sed -i "s|%HUAWEI1|${Erzeugung}|;s|%HUAWEI2|${PVStatus}|" "${workfile}"
        mbid="${5:-${loggermodbusid}}"  # diese ID muss angesprochen werden
      fi

      sed -i "s|%IP|${ip}|;s|%MBID|${mbid}|;s|%TOKEN|${authToken}|" "${workfile}"
      if [[ "${device}" == "meter" && $# -ge 6 ]]; then
        if [[ $serial == "NULL" ]]; then serial=""; fi
        if [[ $muser == "NULL" ]]; then muser=""; fi
        if [[ $mpass == "NULL" ]]; then mpass=""; fi
        sed -i "s|%SERIAL|${serial}|;s|%USER|${muser}|;s|%PASS|${mpass}|" "${workfile}"
      fi

      if [[ "${device}" == "pv" ]]; then
        if [[ $muser == "NULL" ]]; then muser=""; fi
        if [[ $mpass == "NULL" ]]; then mpass=""; fi
        if [[ -z $muser || -z $mpass ]]; then
          # ohne Zugangsdaten die Parameter ganz weglassen, sonst versucht das Binding eine Anmeldung mit leeren Werten
          sed -i 's|, username="%USER", password="%PASS"||' "${workfile}"
        else
          # shellcheck disable=SC2001
          # erst \ und " für den String in der .things-Datei, dann \, & und | für sed maskieren
          muser="$(sed 's/[\"]/\\&/g' <<< "$muser" | sed 's/[\&|]/\\&/g')"
          # shellcheck disable=SC2001
          mpass="$(sed 's/[\"]/\\&/g' <<< "$mpass" | sed 's/[\&|]/\\&/g')"
          sed -i "s|%USER|${muser}|;s|%PASS|${mpass}|" "${workfile}"
        fi
      fi

      if [[ "${device}" == "pv" && "${default}" == "sofarsolar" ]]; then
        sed -i "s|%IP|${ip}|;s|%MODEL|${model}|;s|%SERIAL|${serial}|" "${workfile}"
      fi

      if [[ -f ${destfile} ]] && cmp -s "${workfile}" "${destfile}"; then
        rm -f "${workfile}"	# unverändert: nicht anfassen, sonst lädt openHAB neu
      else
        mv -f "${workfile}" "${destfile}"
        if [[ $(whoami) == "root" ]]; then
          chown "${username:-openhabian}:openhab" "${destfile}"
          chmod 664 "${destfile}"
        fi
      fi
    elif [[ ${2:-${default}} != "custom" ]]; then
      rm -f "$destfile"	# keine Vorlage für diesen Typ: alte Datei entfernen
    fi
  done


  if [[ "${device}" == "pv" ]]; then
    srcfile="${OPENHAB_CONF:-/etc/openhab}/icons/STORE/inverter/${2:-${invertertype}}.png"
    if [[ -f $srcfile ]]; then
      cp "$srcfile" "$inverterPNG"
    fi
    if [[ $(whoami) == "root" ]]; then
      chown "${username:-openhabian}:openhab" "$inverterPNG"
      chmod 664 "$inverterPNG"
    fi
  fi

  echo "OK"
  if [[ -n "$INTERACTIVE" ]]; then
    whiptail --title "Installation erfolgreich" --msgbox "Das Energie Management System nutzt jetzt eine ${2:-${invertertype}} Konfiguration." 8 80
  fi
}


## Generate/copy openHAB config for generic charger
## valid arguments:
## #1 IP address of charger actuator
## #2 user name to access Shelly actuator
## #3 password to access Shelly actuator
##
##    setup_charger(String charger actuator IP,String actuator user name,String actuator password)
##


# TBV: wie leere user/pass abfangen ?
setup_charger() {
  local dir
  local srcfile
  local destfile
  local type
  local cuser
  local cpass


  cuser=${3:-${chargeractuatoruser}}
  if [[ $cuser == "NULL" ]]; then cuser=""; fi
  cpass=${4:-${chargeractuatorpass}}
  if [[ $cpass == "NULL" ]]; then cpass=""; fi

  for component in things items; do
    dir="${OPENHAB_CONF:-/etc/openhab}/${component}/"
    srcfile="${dir}/STORE/Ladeziegel.${component}"
    destfile="${dir}/Ladeziegel.${component}"

    sed -e "s|%ACTUATOR|${1:-${chargeractuator}}|;s|%IP|${2:-${chargeractuatorip}}|;s|%USER|${cuser}|;s|%PASS|${cpass}|" "${srcfile}" > "${destfile}"
  done
}


## Generate/copy openHAB config for heating rod
## valid arguments:
## #1 IP address of heating rod actuator
## #2 user name to access Shelly actuator
## #3 password to access Shelly actuator
##
##    setup_heatingrod(String heating rod actuator IP,String actuator user name,String actuator password)
##


# TBV: wie leere user/pass abfangen ?
setup_heatingrod() {
  local dir
  local srcfile
  local destfile
  local type
  local cuser
  local cpass


  for component in things items rules; do
    dir="${OPENHAB_CONF:-/etc/openhab}/${component}/"
    srcfile="${dir}/STORE/heizstab.${component}"
    destfile="${dir}/heizstab.${component}"

    type=${1:-${heatingrodactuator}}
    if [[ $type == "NULL" ]] || [[ $type == "kein" ]]; then
      if [[ $component == "rules" ]]; then
        rm -f "${destfile}"
	return 0	# damit heizstab.rules nicht erzeugt wird => rules muss als letzte der 3 Komponenten durchlaufen werden
      fi
      if [[ $component == "items" ]]; then
        type=shellypro2-relay
      fi
    fi
    cuser=${3:-${heatingrodactuatoruser}}
    if [[ $cuser == "NULL" ]]; then cuser=""; fi
    cpass=${4:-${heatingrodactuatorpass}}
    if [[ $cpass == "NULL" ]]; then cpass=""; fi

    sed -e "s|%ACTUATOR|${type}|;s|%IP|${2:-${heatingrodactuatorip}}|;s|%USER|${cuser}|;s|%PASS|${cpass}|" "${srcfile}" > "${destfile}"
  done
}


## Generate/copy openHAB config for whitegood appliances
## valid arguments (device type: hc, keine, custom or a Shelly thing type such as shellyplugs):
## #1 #2 #3 type, serial number, IP address of washing machine
## #4 #5 #6 type, serial number, IP address of dish washer
## #7 #8 #9 type, serial number, IP address of fridge
## #10 #11 #12 type, serial number, IP address of freezer
## #13 user name to access Shelly actuators (common to all white good actuators)
## #14 password to access Shelly actuators (common to all white good actuators)
##
## ww.{things,items,rules} are created from STORE/WW/<type>.<device>.<component> for the devices wm sm ks kt:
## hc       Home Connect
## shelly   Shelly actuator, %ACTUATOR = Shelly thing type
## keine    not configured (also NULL/UNDEF/empty): items without channel so rules and widgets find them, no thing
## custom   manual configuration in STORE/WW/custom.<device>.<component>, nothing if that file does not exist
## The fixed whitegood items are in items/weisseWare.items and not touched here.
##
##    setup_whitegood_config(String washer type,String washer serial,String washer IP,
##                           String dish washer type,String dish washer serial,String dish washer IP,
##                           String fridge type,String fridge serial,String fridge IP,
##                           String freezer type,String freezer serial,String freezer IP,
##                           String actuator user name,String actuator password)
##


setup_whitegood_config() {
  local actuator
  local dir
  local srcfile
  local destfile
  local devtype
  local type
  local wuser
  local wpass

  wuser=${13:-${whitegooduser}}
  if [[ $wuser == "NULL" ]]; then wuser=""; fi
  wpass=${14:-${whitegoodpass}}
  if [[ $wpass == "NULL" ]]; then wpass=""; fi

  for component in things items rules; do
    dir="${OPENHAB_CONF:-/etc/openhab}/${component}"
    destfile="${dir}/ww.${component}"
    rm -f "${destfile}"; touch "${destfile}"

    for d in wm sm ks kt; do
      case $d in
        wm) devtype=${1:-${washertype}};;
        sm) devtype=${4:-${dishwashertype}};;
        ks) devtype=${7:-${fridgetype}};;
        kt) devtype=${10:-${freezertype}};;
      esac
      actuator=""
      case $devtype in
        hc|custom) type=$devtype;;
        ""|keine|NULL|UNDEF) type=keine;;
        *) type=shelly; actuator=$devtype;;
      esac
      srcfile="${dir}/STORE/WW/${type}.${d}.${component}"

      if [[ -f ${srcfile} ]]; then
        sed -e "s|%ACTUATOR|${actuator}|;s|%WTYPE|${1:-${washertype}}|;s|%WSERIAL|${2:-${hcwasherserial}}|;s|%IPW|${3:-${washingmachineip}}|;s|%DTYPE|${4:-${dishwashertype}}|;s|%DSERIAL|${5:-${hcdishwasherserial}}|;s|%IPS|${6:-${dishwasherip}}|;s|%KTYPE|${7:-${fridgetype}}|;s|%KSERIAL|${8:-${hcfridgeserial}}|;s|%IPK|${9:-${fridgeip}}|;s|%TTYPE|${10:-${freezertype}}|;s|%TSERIAL|${11:-${hcfreezerserial}}|;s|%IPT|${12:-${freezerip}}|;s|%USER|${wuser}|;s|%PASS|${wpass}|" "${srcfile}" >> "${destfile}"
      fi
    done
  done
}



## Generate/copy openHAB config for a wallbox
## valid arguments:
##
## #1 wallbox type (from EVCC)
## abl cfos easee eebus evsewifi go-e go-e-v3 heidelberg keba mcc nrgkick-bluetooth nrgkick-connect
## openwb phoenix-em-eth phoenix-ev-eth phoenix-ev-ser simpleevse wallbe warp
## #2 IP address of wallbox
## #3 Modbus ID (address) of wallbox
## #4 Wallbox Auth user
## #5 Wallbox Auth password
## #6 Wallbox ID z.B. SKI
## #7 EVCC token
## #8 car 1 type (from EVCC)
## audi bmw carwings citroen ds opel peugeot fiat ford kia hyundai mini nissan niu tesla
## renault ovms porsche seat skoda enyaq vw id volvo tronity
## #9 car 1 name
## #10 car 1 VIN Vehicle Identification Number
## #11 car 1 capacity
## #12 car 1 username in car manufacturer's online portal
## #13 car 1 password for account in car manufacturer's online portal
## #14/#15-#22/#23 car 1 generic parameter #1-5 and values #1-5
## e.g. for car 1 specific parameters CAR1PARAM[1-5] and values CAR1VALUE[1-5] like for tokens in car manufacturer's online portal
## #24 car 2 type (from EVCC)
## audi bmw carwings citroen ds opel peugeot fiat ford kia hyundai mini nissan niu tesla
## renault ovms porsche seat skoda enyaq vw id volvo tronity
## #25 car 2 name
## #26 car 2 VIN Vehicle Identification Number
## #27 car 2 capacity
## #28 car 2 username in car manufacturer's online portal
## #29 car 2 password for account in car manufacturer's online portal
## #30/#31 - #38/#39 car 2 generic parameter #1-5 e.g. for car 2 specific parameters CAR2PARAM[1-5] and values CAR2VALUE[1-5]
## #40 grid usage cost per kWh in EUR ("0.40")
## #41 grid feedin compensation cost per kWh in EUR
## #42 excess power required to start charging 
## #43 max power to get from grid while charging 
##
##
##    setup_wb_config(String wallbox typ, .... )  - all arguments are of type String
##
setup_wb_config() {
  local temp
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"
  local wallboxPNG="${OPENHAB_CONF:-/etc/openhab}/icons/classic/wallbox.png"
  local srcfile
  local destfile
  # shellcheck disable=SC2155
  local evccuser="$(systemctl show -pUser evcc | cut -d= -f2)"
  # shellcheck disable=SC2155
  local evccdir=$(eval echo "~${evccuser:-${username:-openhabian}}")
  local evccConfig="${evccdir}/evcc.yaml"


  function uncomment {
    if ! sed -e "/$1/s/^$1//g" -i "$2"; then echo "FAILED (uncomment)"; return 1; fi
  }


  if [[ -n "$UNATTENDED" ]]; then
    echo -n "$(timestamp) [storm.house] wallbox installation... "
    if [[ -z "${1:-$wallboxtype}" ]]; then echo "SKIPPED (no wallbox defined)"; return 1; fi
  fi

  for component in things items rules; do
    rm -f "${OPENHAB_CONF:-/etc/openhab}/${component}/wb.${component}"
    srcfile="${OPENHAB_CONF:-/etc/openhab}/${component}/STORE/${1:-${wallboxtype}}.${component}"
    destfile="${OPENHAB_CONF:-/etc/openhab}/${component}/wb.${component}"
    if [[ ${1:-${wallboxtype}} == "wbcustom" ]] && [[ ! -f ${srcfile} ]]; then
      srcfile="${srcfile}-template"
    fi
    if ! [[ -f ${srcfile} ]]; then
      srcfile="${OPENHAB_CONF:-/etc/openhab}/${component}/STORE/evcc.${component}"
    fi
    if [[ -f ${srcfile} ]]; then  # evcc.rules existiert ggfs. nicht
      cp "${srcfile}" "${destfile}"
      if [[ $(whoami) == "root" ]]; then
        chown "${username:-openhabian}:openhab" "${OPENHAB_CONF:-/etc/openhab}/${component}/wb.${component}"
        chmod 664 "${OPENHAB_CONF:-/etc/openhab}/${component}/wb.${component}"
      fi
    fi
  done

  srcfile="${OPENHAB_CONF:-/etc/openhab}/icons/STORE/wallbox/${1:-${wallboxtype}}.png"
  if [[ -f $srcfile ]]; then
    cp "$srcfile" "$wallboxPNG"
  fi
  if [[ $(whoami) == "root" ]]; then
    chown "${username:-openhabian}:openhab" "$wallboxPNG"
    chmod 664 "$wallboxPNG"
  fi

  token=${7:-${evcctoken}}
  if [[ $token = "NULL" ]]; then
    token=${evcctoken}
  fi
  if [[ $token == *.zip ]]; then   # evcctoken.zip konnte nicht entpackt werden (install_evcc_token)
    token=""
  fi
  temp="$(mktemp "${TMPDIR:-/tmp}"/evcc.XXXXX)"
  cp "${includesDir}/EVCC/evcc.yaml-template" "$temp"


  sed -e "s|%WBTYPE|${1:-${wallboxtype:-demo-charger}}|;s|%IP|${2:-${wallboxip:-192.168.178.200}}|;s|%MBID|${3:-${wallboxmodbusid}}|;s|%WBUSER|${4:-${wallboxuser}}|;s|%WBPASS|${5:-${wallboxpass}}|;s|%WBID|${6:-${wallboxid}}|;s|%TOKEN|${token}|;s|%CAR1TYPE|${8:-${car1type:-offline}}|;s|%CAR1NAME|${9:-${car1name:-meinEAuto1}}|;s|%CAR1VIN|${10:-${car1vin:-0000000000}}|;s|%CAR1CAPACITY|${11:-${car1capacity:-50}}|;s|%CAR1USER|${12:-${car1user:-user}}|;s|%CAR1PASS|${13:-${car1pass:-pass}}|;s|%CAR1PARAM1|${14:-${car1param1}}|;s|%CAR1VALUE1|${15:-${car1value1}}|;s|%CAR1PARAM2|${16:-${car1param2}}|;s|%CAR1VALUE2|${17:-${car1value2}}|;s|%CAR1PARAM3|${18:-${car1param3}}|;s|%CAR1VALUE3|${19:-${car1value3}}|;s|%CAR1PARAM4|${20:-${car1param4}}|;s|%CAR1VALUE4|${21:-${car1value4}}|;s|%CAR1PARAM5|${22:-${car1param5}}|;s|%CAR1VALUE5|${23:-${car1value5}}|;s|%CAR2TYPE|${24:-${car2type:-offline}}|;s|%CAR2NAME|${25:-${car2name:-meinEAuto2}}|;s|%CAR2VIN|${26:-${car2vin:-0000000000}}|;s|%CAR2CAPACITY|${27:-${car2capacity:-50}}|;s|%CAR2USER|${28:-${car2user:-user}}|;s|%CAR2PASS|${29:-${car2pass:-pass}}|;s|%CAR2PARAM1|${30:-${car2param1}}|;s|%CAR2VALUE1|${31:-${car2value1}}|;s|%CAR2PARAM2|${32:-${car2param2}}|;s|%CAR2VALUE2|${33:-${car2value2}}|;s|%CAR2PARAM3|${34:-${car2param3}}|;s|%CAR2VALUE3|${35:-${car2value3}}|;s|%CAR2PARAM4|${36:-${car2param4}}|;s|%CAR2VALUE4|${37:-${car2value4}}|;s|%CAR2PARAM5|${38:-${car2param5}}|;s|%CAR2VALUE5|${39:-${car2value5}}|;s|%GRIDCOST|${40:-${gridcost:-40}}|;s|%FEEDINCOMPENSATION|${41:-${feedincompensation:-8.2}}|;s|%CHARGEMINEXCESS|${42:-${chargeminexcess:-2000}}|;s|%CHARGEMAXGRID|${43:-${chargemaxgrid:-2000}}|" "$temp" | grep -Evi ': NULL$' > "$evccConfig"

  rm -f "${temp}"

  # deprecated Befehl in evcc
#  if ! grep -Eq "[[:space:]]certificate" "${evccConfig}"; then
#    evcc eebus-cert -c "${evccConfig}" | tail +5 >> "$evccConfig"
#  fi
  if [[ ${6:-${wallboxid}} != "" && ${6:-${wallboxid}} != "1234567890abcdef" ]] && [[ ${1:-${wallboxtype}} == "eebus" || ${1:-${wallboxtype}} == "elliconnect" || ${1:-${wallboxtype}} == "ellipro" ]]; then
    uncomment "#SKI" "${evccConfig}"
  fi
  # Wallbox-Templates mit Modbus/TCP (evcc 0.318.1–0.319.1, templates/definition/charger: modbus-Auswahl tcpip)
  local modbusTcpWallboxen="abb abl-em4 alfen alpitronic ambibox amperfied amperfied-solar bender-cc bender-icc chargex compleo-duo compleo-solo dadapower delta em2go em2go-duo enovates etek foxess-evc goodwe-wallbox hesotec innogy-ebox kathrein keba-modbus keba-modbus-p40 mennekes-hcc3 neoom-n neoom-n-plus nrggen2 obo openwb-2.0 peblar phoenix-charx phoenix-em-eth phoenix-ev-eth pracht-alpha raedian schneider-evlink-v3 senec-plus senec-premium sigenergy sigenergy-evdc sungrow versicharge vestel victron victron-evcs voltie"
  if [[ " ${modbusTcpWallboxen} " == *" ${1:-${wallboxtype}} "* ]] && [[ -n ${3:-${wallboxmodbusid}} && ${3:-${wallboxmodbusid}} != "NULL" ]]; then
    uncomment "#TCPMODBUS" "${evccConfig}"
  fi
  if [[ ${4:-${wallboxuser}} != "" && ${4:-${wallboxuser}} != "NULL" ]]; then
    uncomment "#AUTHUSER" "${evccConfig}"
  fi
  if [[ ${5:-${wallboxpass}} != "" && ${5:-${wallboxpass}} != "NULL" ]]; then
    uncomment "#AUTHPASS" "${evccConfig}"
  fi

  if [[ ${14:-${car1param1}} != "" && ${14:-${car1param1}} != "NULL" ]]; then
    uncomment "#CAR1PARAM1" "${evccConfig}"
  fi
  if [[ ${16:-${car1param2}} != "" && ${16:-${car1param2}} != "NULL" ]]; then
    uncomment "#CAR1PARAM2" "${evccConfig}"
  fi
  if [[ ${18:-${car1param3}} != "" && ${18:-${car1param3}} != "NULL" ]]; then
    uncomment "#CAR1PARAM3" "${evccConfig}"
  fi
  if [[ ${20:-${car1param4}} != "" && ${20:-${car1param4}} != "NULL" ]]; then
    uncomment "#CAR1PARAM4" "${evccConfig}"
  fi
  if [[ ${22:-${car1param5}} != "" && ${22:-${car1param5}} != "NULL" ]]; then
    uncomment "#CAR1PARAM5" "${evccConfig}"
  fi
  if [[ ${30:-${car2param1}} != "" && ${30:-${car2param1}} != "NULL" ]]; then
    uncomment "#CAR2PARAM1" "${evccConfig}"
  fi
  if [[ ${32:-${car2param2}} != "" && ${32:-${car2param2}} != "NULL" ]]; then
    uncomment "#CAR2PARAM2" "${evccConfig}"
  fi
  if [[ ${34:-${car2param3}} != "" && ${34:-${car2param3}} != "NULL" ]]; then
    uncomment "#CAR2PARAM3" "${evccConfig}"
  fi
  if [[ ${36:-${car2param4}} != "" && ${36:-${car2param4}} != "NULL" ]]; then
    uncomment "#CAR2PARAM4" "${evccConfig}"
  fi
  if [[ ${38:-${car2param5}} != "" && ${38:-${car2param5}} != "NULL" ]]; then
    uncomment "#CAR2PARAM5" "${evccConfig}"
  fi

  # ACHTUNG: Beim Aufruf aus Grundfunktionen.rules 
  # für den Normalfall (= kein Autotyp, der besonderer Parameter bedarf) muss user/password angegeben werden
  # bei manchen Autotypen dürfen diese aber nicht benutzt werde (evcc startet dann mit "invalid parameter" nicht)
  # => user/pw aus param #12/#13 bzw. #28/#29 checken und nur uncommenten, wenn nicht NULL
  if [[ ${12:-${car1user}} != "" && ${12:-${car1user}} != "NULL" ]]; then
    uncomment "#CAR1USERPASS" "${evccConfig}"
  fi
  if [[ ${28:-${car2user}} != "" && ${28:-${car2user}} != "NULL" ]]; then
    uncomment "#CAR2USERPASS" "${evccConfig}"
  fi

  if [[ ${1:-${wallboxtype}} == "demo-charger" ]]; then
    rm -f "$evccConfig"
  fi

  echo "OK"
  if [[ -n "$INTERACTIVE" ]]; then
    whiptail --title "Installation erfolgreich" --msgbox "Das Energie Management System steuert jetzt eine ${1:-${wallboxtype}} Wallbox." 8 80
  fi
}


## setup OH config for electricity provider
##
## Valid Arguments:
##
## #1 tariff type: flat tibber entsoe awattar
## #2 base tariff (to add to dyn. price)
## #3 tariff homeID
## #4 tariff token
##
##    setup_power_config()
##
setup_power_config() {
  local temp
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"
  local srcfile
  local destfile
  local workfile


  if [[ -n "$UNATTENDED" ]]; then
    echo -n "$(timestamp) [storm.house] power tariff setup ... "
    if [[ -z "${1:-$tarifftype}" ]]; then echo "SKIPPED (no power provider defined)"; return 1; fi
  fi
  if [[ -n "$INTERACTIVE" ]]; then
    if [[ -z "${1:-$tarifftype}" ]]; then
      if ! tarifftype="$(whiptail --title "Stromtarif Auswahl" --cancel-button Cancel --ok-button Select --menu "\\nWählen Sie den Stromtarif aus" 5 80 0 "flat" "normaler Stromtarif (flat)" "awattar" "aWATTar" "tibber" "Tibber" "entsoe" "Entso-E" 3>&1 1>&2 2>&3)"; then unset tarifftype; return 1; fi
    fi
  fi

  for component in things items rules; do
    srcfile="${OPENHAB_CONF:-/etc/openhab}/${component}/STORE/tariffs/${1:-${tarifftype}}.${component}"
    destfile="${OPENHAB_CONF:-/etc/openhab}/${component}/netz.${component}"
    if [[ -f ${srcfile} ]]; then
      # Zieldatei erst in einer Arbeitskopie erzeugen und nur ersetzen, wenn sich der Inhalt ändert: jedes Neuschreiben lässt
      # openHAB neu laden (bei .items alle Regeln inkl. "System started" -> Erstinitialisierung -> Tarifauswahl -> setup_power_config)
      workfile="$(mktemp "${destfile}.XXXXXX.tmp")"
      cp -p "${srcfile}" "${workfile}"
      if [[ ${component} == "things" ]]; then
        case "${1:-$tarifftype}" in
          tibber) sed -i "s|%HOMEID|${3:-${tariffhomeid}}|;s|%TOKEN|${4:-${tarifftoken}}|" "${workfile}";;
          awattar) sed -i "s|%BASEPRICE|${2:-${basetariff}}|" "${workfile}";;
        esac
      fi
      if [[ -f ${destfile} ]] && cmp -s "${workfile}" "${destfile}"; then
        rm -f "${workfile}"	# unverändert: nicht anfassen, sonst lädt openHAB neu
      else
        mv -f "${workfile}" "${destfile}"
        if [[ $(whoami) == "root" ]]; then
          chown "${username:-openhabian}:openhab" "${destfile}"
          chmod 664 "${destfile}"
        fi
      fi
    else
      rm -f "${destfile}"	# keine Vorlage für diesen Tarif: alte Datei entfernen
    fi
  done
  
  if [[ -n "$INTERACTIVE" ]]; then
    whiptail --title "Setup erfolgreich" --msgbox "Das Energie Management System nutzt jetzt einen ${2:-${tarifftype}} Stromtarif." 8 80
  fi
}


## setup OH config for heat pump selection
##
## Valid Arguments:
##
## #1 heat pump model
## #2 IP address of heat pump controller or SGready actuator
## #3 port of heat pump controller
## #4 heat pump Modbus ID (if applicable)
## #5 type of SGready actuator (if applicable)
## #6 SGready actuator auth user (if applicable)
## #7 SGready actuator auth password (if applicable)
##
##    setup_hp_config()
##
setup_hp_config() {
  local temp
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"
  local srcfile
  local muser
  local mpass
  local typ="${1:-${heatpumptype}}"
  local conf="${OPENHAB_CONF:-/etc/openhab}"
  local destfile
  local tmpfile


  if [[ -n "$UNATTENDED" ]]; then
    echo -n "$(timestamp) [storm.house] heat pump setup ... "
    if [[ -z "${1:-$heatpumptype}" ]]; then echo "SKIPPED (no heat pump model defined)"; return 1; fi
  fi

  # die Auswahl im UI heißt luxtronic-alt, die Vorlage luxtronik-alt
  if [[ $typ == "luxtronic-alt" ]]; then typ="luxtronik-alt"; fi

  muser=${6:-${heatpumpuser}}
  if [[ $muser == "NULL" ]]; then muser=""; fi
  mpass=${7:-${heatpumppass}}
  if [[ $mpass == "NULL" ]]; then mpass=""; fi

  # Jede Datei erst fertig aufbauen und nur bei geändertem Inhalt in einem Schritt ersetzen: löschen, kopieren und sed auf
  # der Zieldatei ließ openHAB sie bei jedem Aufruf (auch nur IP, Port, Modbus-ID, Relais geändert) mehrfach laden und nach
  # jeder Änderung der Items alle Regeln neu aufbauen. Lädt openHAB währenddessen eine andere Regeldatei, kann das
  # scheitern ("is either empty or cannot be parsed correctly"), ihre Regeln fehlen dann bis zum nächsten Speichern.
  for component in things items rules; do
    destfile="${conf}/${component}/heizung.${component}"
    tmpfile="${conf}/${component}/.heizung.${component}.new"	# die Endung "new" lädt openHAB nicht
    srcfile="${conf}/${component}/STORE/wp/${typ}.${component}"
    # luxtronik-alt hat nur eine eigene things-Vorlage (anderer Port), Items und Regeln sind die von luxtronik
    if ! [[ -f $srcfile ]] && [[ $typ == "luxtronik-alt" ]]; then
      srcfile="${conf}/${component}/STORE/wp/luxtronik.${component}"
    fi
    # custom: ohne eigene Datei des Benutzers die mitgelieferte Vorlage verwenden (wie bei pv, wb und FNN)
    if ! [[ -f $srcfile ]] && [[ $typ == "custom" ]]; then
      srcfile="${srcfile}-template"
    fi
    # nicht jeder Typ hat jede Vorlage (z. B. keine: nur items): ohne Vorlage die Datei des vorherigen Typs entfernen
    if ! [[ -f $srcfile ]]; then
      rm -f "$destfile"
      continue
    fi
    if ! cp -p "$srcfile" "$tmpfile"; then return 1; fi
    case "$component" in
      things) sed -i "s|%IP|${2:-${heatpumpip}}|;s|%PORT|${3:-${heatpumpport:-8889}}|;s|%MBID|${4:-${heatpumpmodbusid:-1}}|;s|%RELAY|${5:-${sgractuator:-shelly25-relay}}|;s|%USER|${muser}|;s|%PASS|${mpass}|" "$tmpfile";;
      items) sed -i "s|%RELAY|${5:-${sgractuator:-shelly25-relay}}|" "$tmpfile";;
    esac
    if cmp -s "$tmpfile" "$destfile"; then
      rm -f "$tmpfile"
      continue
    fi
    if [[ $(whoami) == "root" ]]; then
      chown "${username:-openhabian}:openhab" "$tmpfile"
      chmod 664 "$tmpfile"
    fi
    mv -f "$tmpfile" "$destfile"
  done
  return 0
}


## Generate/copy openHAB config for the indoor temperature/presence sensor (#570)
##
## Valid Arguments:
##
## #1 sensor type: keine, custom or a template in STORE/innentemp (shellyht, shellyplusht, shellymotion, shellyplus1-addon, shellyuni)
## #2 IP address of the sensor
## #3 sensor auth user (if applicable)
## #4 sensor auth password (if applicable)
##
## things/items innentemperatur.* are created from {things,items}/STORE/innentemp/<type>.{things,items} (custom: without own file the
## supplied *-template), keine removes them. The items file links InnentemperaturShelly (group Innentemperaturen) and for motion sensors
## RaumbenutzungShelly (group Raumbenutzung).
##
##    setup_indoortemp_config()
##
setup_indoortemp_config() {
  local conf="${OPENHAB_CONF:-/etc/openhab}"
  local typ="${1:-${indoortemptype:-keine}}"
  local cuser
  local cpass
  local srcfile
  local destfile
  local tmpfile

  cuser=${3:-${indoortempuser}}
  if [[ $cuser == "NULL" ]]; then cuser=""; fi
  cpass=${4:-${indoortemppass}}
  if [[ $cpass == "NULL" ]]; then cpass=""; fi

  # things vor items, damit die Kanäle beim Verlinken schon existieren; nur bei geändertem Inhalt in einem Schritt ersetzen (siehe setup_hp_config)
  for component in things items; do
    destfile="${conf}/${component}/innentemperatur.${component}"
    tmpfile="${conf}/${component}/.innentemperatur.${component}.new"
    srcfile="${conf}/${component}/STORE/innentemp/${typ}.${component}"
    if ! [[ -f $srcfile ]] && [[ $typ == "custom" ]]; then
      srcfile="${srcfile}-template"
    fi
    if [[ $typ == "keine" ]] || [[ $typ == "NULL" ]] || ! [[ -f $srcfile ]]; then
      rm -f "$destfile"
      continue
    fi
    if ! cp -p "$srcfile" "$tmpfile"; then return 1; fi
    sed -i "s|%IP|${2:-${indoortempip}}|;s|%USER|${cuser}|;s|%PASS|${cpass}|" "$tmpfile"
    if cmp -s "$tmpfile" "$destfile"; then
      rm -f "$tmpfile"
      continue
    fi
    if [[ $(whoami) == "root" ]]; then
      chown "${username:-openhabian}:openhab" "$tmpfile"
      chmod 664 "$tmpfile"
    fi
    mv -f "$tmpfile" "$destfile"
  done
  return 0
}

####### TODO TODO ####### TODO TODO ####### TODO TODO ####### TODO TODO #########

## setup OH config for FNN limits signalling §14a EnWG, §9 EEG
##
## Valid Arguments:
##
## #1 type of actuator for FNN signalling
## #2 IP address of main FNN actuator
## #3 type of secondary (LPP only) FNN actuator (if applicable)
## #4 IP address of secondary (LPP only) FNN actuator (if applicable)
## #5 actuator auth user (if applicable)
## #6 actuator auth password (if applicable)
##
##    setup_fnn_config()
##
setup_fnn_config() {
  local dir
  local srcfile
  local destfile
  local fnnuser
  local fnnpass


  for component in things items; do
    dir="${OPENHAB_CONF:-/etc/openhab}/${component}/"
    srcfile="${dir}/STORE/FNNSignalisierung.${component}"
    destfile="${dir}/FNNSignalisierung.${component}"
    if [[ ${1:-${fnnactuator}} == "custom" ]] && [[ ! -f ${srcfile} ]]; then
      srcfile="${srcfile}-template"
    fi

    fnnuser=${5:-${fnnuser}}
    if [[ $fnnuser == "NULL" ]]; then fnnuser=""; fi
    fnnpass=${6:-${fnnpass}}
    if [[ $fnnpass == "NULL" ]]; then fnnpass=""; fi

    if [[ ${1:-${fnnactuator1}} == "NULL" ]]; then
      rm -f "${destfile}"
      return;
    fi

    sed -e "s|%RELAY1|${1:-${fnnactuator1}}|;s|%IP1|${2:-${fnnactuator1ip}}|;s|%RELAY2|${3:-${fnnactuator2}}|;s|%IP2|${4:-${fnnactuator2ip}}|;s|%USER|${fnnuser}|;s|%PASS|${fnnpass}|" "${srcfile}" > "${destfile}"
  done
}


## setup OH config for solar forecast (solarforecast binding, forecast.solar)
## generates things/forecastsolar.things from things/STORE/forecastsolar.things,
## called by the EMS rule GK-24 whenever one of the parameters changes
##
## Valid Arguments:
##
## #1 latitude
## #2 longitude
## #3 declination (degrees, without unit)
## #4 azimuth (degrees, 0 = south, without unit)
## #5 kWp (decimal point, without unit)
## #6 horizon (comma separated degrees from north, at least 12 values, or empty)
## #7-#9 optional 2nd plane: declination, azimuth, kWp (kWp empty or 0 = no 2nd plane)
## #10-#12 optional 3rd plane: declination, azimuth, kWp (kWp empty or 0 = no 3rd plane)
## #5 is the kWp of plane 1 only. The template marks the blocks of planes 2/3 with the lines //%FLAECHEn and
## //%FLAECHEn-ENDE: an unused plane's block is removed, otherwise only the marker lines.
##
##    setup_forecastsolar(String lat, String lon, String declination, String azimuth, String kwp, String horizon
##                        [, String declination2, String azimuth2, String kwp2 [, String declination3, String azimuth3, String kwp3]])
##
setup_forecastsolar() {
  local thing=forecastsolar.things
  local dir="${OPENHAB_CONF:-/etc/openhab}/things"
  local srcfile="${dir}/STORE/${thing}"
  local destfile="${dir}/${thing}"
  local workfile
  local horizon="${6// /}"

  if [[ $# -lt 5 ]]; then echo "FAILED (setup_forecastsolar: need lat lon declination azimuth kwp [horizon [dec2 az2 kwp2 [dec3 az3 kwp3]]])"; return 1; fi
  if ! [[ -f ${srcfile} ]]; then echo "FAILED (setup_forecastsolar: ${srcfile} missing)"; return 1; fi
  if [[ $horizon == "NULL" ]]; then horizon=""; fi

  # planes 2 and 3: substitute the numbered placeholders BEFORE the plain ones (%AZIMUTH would also match %AZIMUTH2)
  local -a sedargs=()
  local n dec az kwp
  for n in 2 3; do
    if [[ $n == 2 ]]; then dec="${7}"; az="${8}"; kwp="${9}"; else dec="${10}"; az="${11}"; kwp="${12}"; fi
    if [[ -n $kwp && $kwp != "NULL" ]] && awk -v k="$kwp" 'BEGIN { exit !(k + 0 > 0) }'; then
      if [[ -z $dec || -z $az ]]; then echo "FAILED (setup_forecastsolar: plane ${n} needs declination and azimuth)"; return 1; fi
      sedargs+=(-e "/^\/\/%FLAECHE${n}\(-ENDE\)\?\r\?$/d" -e "s|%DECLINATION${n}|${dec}|;s|%AZIMUTH${n}|${az}|;s|%KWP${n}|${kwp}|")
    else
      sedargs+=(-e "/^\/\/%FLAECHE${n}\r\?$/,/^\/\/%FLAECHE${n}-ENDE\r\?$/d")
    fi
  done

  workfile="$(mktemp "${dir}/.${thing}.XXXXXX")" || return 1
  sed "${sedargs[@]}" -e "s|%LAT|${1}|;s|%LON|${2}|;s|%DECLINATION|${3}|;s|%AZIMUTH|${4}|;s|%KWP|${5}|;s|%HORIZON|${horizon}|" "${srcfile}" > "${workfile}"
  if [[ -f ${destfile} ]] && cmp -s "${workfile}" "${destfile}"; then
    rm -f "${workfile}"	# unchanged: do not touch, else openHAB reloads the thing (and fetches forecast.solar again)
    echo "unchanged"
  else
    chmod 664 "${workfile}"
    mv -f "${workfile}" "${destfile}"
    if [[ $(whoami) == "root" ]]; then
      chown "${username:-openhabian}:openhab" "${destfile}"
    fi
    echo "written"
  fi
}


## setup OH config for Telegram
##
## Valid Arguments:
##
## #1 bot token
## #2 chat ID(s)
##
##    setup_telegram()
##
setup_telegram() {
  local thing=telegram.things
  local dir="${OPENHAB_CONF:-/etc/openhab}/things/"
  local srcfile="${dir}/STORE/${thing}"
  local destfile="${dir}/${thing}"


  sed -e "s|%BOTTOKEN|${1:-${telegrambottoken}}|;s|%CHATIDS|${2:-${telegramchatids}}|" "${srcfile}" > "${destfile}"
}


## replace OH logo
## Attention needs to work across versions, logo has to be SVG (use inkscape to embed PNG in SVG)
##
##    replace_logo()
##
replace_logo() {
  local JAR
  # shellcheck disable=SC2125
  #local logoInJAR=app/assets/openhab-logo*.svg
  local logoInJAR="app/images/openhab-logo*.svg app/assets/openhab-logo*.svg"
  local logoNew="${BASEDIR:-/opt/openhabian}/includes"/logo.svg


  # shellcheck disable=SC2012
  JAR=$(ls -1t /usr/share/openhab/runtime/system/org/openhab/ui/bundles/org.openhab.ui/*/org.openhab.ui-*.jar | sort -ru | head -1)
  rm -rf "app"
  # shellcheck disable=SC2086
  unzip -qq "$JAR" $logoInJAR
  # shellcheck disable=SC2045,SC2086
  for s in $(ls -1 $logoInJAR 2>/dev/null); do
    cp "$logoNew" "$s"
  done
  if ! cond_redirect zip -r "$JAR" app; then echo "FAILED (replace logo)"; fi
  rm -rf app
  # The UI server prefers precompressed copies (.br/.gz) of a file if present: they would still contain the old logo,
  # so remove the precompressed copies of the replaced logos from the JAR (none exist in 5.3, but e.g. favicon.svg has them)
  local precompressed
  precompressed="$(unzip -Z1 "$JAR" | grep -E '^app/(images|assets)/openhab-logo[^/]*\.svg\.(gz|br)$')"
  if [[ -n $precompressed ]]; then
    # shellcheck disable=SC2086
    if ! cond_redirect zip -d "$JAR" $precompressed; then echo "FAILED (remove precompressed logos)"; fi
  fi
  # a running openHAB keeps serving the UI bundle from its cache until it is reloaded
  ui_bundle_update
}


## Reload the openHAB main UI bundle so a modified JAR (e.g. replaced logo) is served.
## openHAB runs bundles from its own copy in the cache (userdata/cache), so changes to
## the JAR in runtime/system only take effect after 'bundle:update' (or a cache clean).
## Skipped silently if openHAB is not running, the console key is missing or the UI
## bundle is not installed yet (first start): openHAB then reads the new JAR anyway.
##
##    ui_bundle_update()
##
ui_bundle_update() {
  local key="${OPENHAB_USERDATA:-/var/lib/openhab}/etc/openhab_rsa"
  local console="/usr/bin/ssh -p 8101 -o StrictHostKeyChecking=no -o BatchMode=yes -o ConnectTimeout=10 -i ${key} openhab@localhost"
  local bundle="Active.*org\\.openhab\\.ui\\s*$"

  if ! systemctl -q is-active openhab || ! [[ -f $key ]]; then return 0; fi
  # shellcheck disable=SC2086
  if ! $console "bundle:list -s org.openhab.ui" 2> /dev/null | grep -q "$bundle"; then return 0; fi
  echo -n "$(timestamp) [storm.house] Reloading openHAB UI bundle... "
  # the console session is closed by the server while the bundle restarts, so check the result afterwards
  # shellcheck disable=SC2086
  cond_redirect $console "bundle:update org.openhab.ui"
  sleep 5
  # shellcheck disable=SC2086
  if $console "bundle:list -s org.openhab.ui" 2> /dev/null | grep -q "$bundle"; then echo "OK"; else echo "FAILED"; return 1; fi
}


##
##    install_extras()
##
install_extras() {
  # shellcheck disable=SC2034
  local consoleProperties="${OPENHAB_USERDATA:-/var/lib/openhab}/etc/org.apache.karaf.shell.cfg"
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"
  local deckey="/etc/ssl/private/ems.key"
  local sudoersFile="011_ems"
  local sudoersPath="/etc/sudoers.d"
  local addonsCfg="${OPENHAB_CONF:-/etc/openhab}/services/addons.cfg"


  if [[ $(whoami) == "root" ]]; then
    if [[ ! -f /usr/local/sbin/upgrade_ems ]]; then
      if ! cond_redirect ln -fs "${includesDir}/setup_ems_hw" /usr/local/sbin/upgrade_ems; then echo "FAILED (install upgrade_ems script)"; fi
    fi

    # shellcheck disable=SC2013
    for z in $(grep -E '^setup_.*\(\) \{$' /opt/openhabian/functions/storm.house.bash |cut -d'(' -f1); do
      if [[ ! -f /usr/local/sbin/$z ]]; then
        if ! cond_redirect ln -fs "${includesDir}/setup_ems_hw" "/usr/local/sbin/$z"; then echo "FAILED (install $z script)"; return 1; fi
      fi
    done
  fi

  cond_redirect install -m 640 "${BASEDIR:-/opt/openhabian}/includes/${sudoersFile}" "${sudoersPath}/"
  if ! cond_redirect sed -i -e 's|^sshHost = .*$|sshHost = 0.0.0.0|g' "$consoleProperties"; then echo "FAILED (sshHost in shell.cfg)"; fi

  cond_redirect install -m 644 "${includesDir}/openhab_rsa.pub" "${OPENHAB_USERDATA:-/var/lib/openhab}/etc/"
  cond_redirect install -m 600 "${includesDir}/openhab_rsa" "${OPENHAB_USERDATA:-/var/lib/openhab}/etc/"
  cond_redirect chown "${username:-openhabian}:openhab" "${OPENHAB_USERDATA:-/var/lib/openhab}/etc/openhab_rsa*"
  cond_redirect install -m 640 "${includesDir}/generic/ems.key" $deckey

  (echo suggestionFinderIp=false; echo suggestionFinderMdns=false; echo suggestionFinderUpnp=false) >> "${addonsCfg}"
}

## Install or remove Claude Code (Anthropic) for the default user. The storm.house support uses it to analyse
## reported problems directly on this instance (access via tailscale VPN / admin SSH key, see add_admin_ssh_key).
## No credentials are stored: whoever analyses logs in within the session (claude, /login) and logs out afterwards.
## Native installer from claude.ai: installs to ~/.local/bin/claude and ~/.local/share/claude; there is no
## 32 bit build, so armv6l/armv7l are skipped. Unattended installation is skipped with claudecode != enable.
## Valid arguments: "install", "remove"
##
##    install_claude_code(String action)
##
install_claude_code() {
  local userName="${username}"
  local installText removeText
  local homeDir

  # Beim direkten Aufruf (ohne openhabian-setup.sh) ist $username nicht gesetzt:
  # dann aus /etc/openhabian.conf lesen, sonst aufrufenden sudo-Benutzer bzw. UID 1000 nehmen
  if [[ -z $userName ]]; then
    userName="$(sed -n 's|^[[:space:]]*username=[[:space:]]*||p' /etc/openhabian.conf 2> /dev/null | tail -1 | tr -d "\"'[:space:]")"
  fi
  if [[ -z $userName ]] || ! id -u "$userName" &> /dev/null; then
    if [[ -n $SUDO_USER ]] && [[ $SUDO_USER != "root" ]]; then
      userName="$SUDO_USER"
    else
      userName="$(getent passwd 1000 | cut -d: -f1)"
    fi
  fi
  userName="${userName:-openhabian}"
  installText="Claude Code (Anthropic) wird für den Benutzer ${userName} installiert.\\nDamit können Sie sich in natürlicher Sprache mit Claude über Ihr System unterhalten: Lassen Sie sich die Funktionsweise des EMS erklären und beobachtetes Verhalten analysieren, z. B. wenn die Heizungs- oder Batteriesteuerung nicht wie erwartet arbeitet. Auch der storm.house-Support kann damit Ihre Instanz analysieren (Zugang über VPN/SSH).\\n\\nStart: per SSH als ${userName} anmelden und claude aufrufen. Nötig ist ein eigenes Anthropic-Konto (Claude-Abo wie Pro oder API-Zugang).\\nEs werden keine Zugangsdaten gespeichert, die Anmeldung erfolgt erst in der jeweiligen Sitzung."
  removeText="Claude Code wird für den Benutzer ${userName} entfernt.\\nEinstellungen und Verlauf in ~/.claude bleiben erhalten und können bei Bedarf von Hand gelöscht werden."

  if [[ $1 != "install" ]] && [[ $1 != "remove" ]]; then return 1; fi
  if [[ $1 == "install" ]]; then
    if [[ -n $UNATTENDED ]] && [[ ${claudecode:-enable} != "enable" ]]; then
      echo "$(timestamp) [openHABian] Claude Code installation... SKIPPED (claudecode=${claudecode})"
      return 0
    fi
    if is_armv6l || is_armv7l; then
      echo "$(timestamp) [openHABian] Claude Code installation... SKIPPED (Claude Code gibt es nur für 64-Bit-Systeme)"
      return 0
    fi
  fi

  homeDir="$(getent passwd "${userName}" | cut -d: -f6)"
  if [[ -z $homeDir ]]; then echo "$(timestamp) [openHABian] Claude Code... FAILED (Benutzer ${userName} fehlt)"; return 1; fi

  if [[ $1 == "remove" ]]; then
    if [[ -n $INTERACTIVE ]]; then
      if (whiptail --title "Claude Code entfernen" --yes-button "Continue" --no-button "Cancel" --yesno "$removeText" 10 80); then echo "OK"; else echo "CANCELED"; return 1; fi
    fi
    echo -n "$(timestamp) [openHABian] Removing Claude Code for ${userName}... "
    if rm -f "${homeDir}/.local/bin/claude" && rm -rf "${homeDir}/.local/share/claude"; then echo "OK"; else echo "FAILED (rm)"; return 1; fi
    return 0
  fi

  if [[ -n $INTERACTIVE ]]; then
    if (whiptail --title "Claude Code installieren" --yes-button "Continue" --no-button "Cancel" --yesno "$installText" 18 80); then echo "OK"; else echo "CANCELED"; return 1; fi
  fi
  echo -n "$(timestamp) [openHABian] Installing Claude Code for ${userName}... "
  # pipefail: sonst gäbe bash bei fehlgeschlagenem Download (leere Eingabe) 0 zurück
  if ! cond_redirect sudo -u "${userName}" -H bash -c 'set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash'; then echo "FAILED (claude.ai/install.sh)"; return 1; fi
  if cond_redirect sudo -u "${userName}" -H "${homeDir}/.local/bin/claude" --version; then echo "OK"; else echo "FAILED (claude --version)"; return 1; fi
}


## Retrieve latest EMS code from website
##
##    upgrade_ems(String full)
##
## Valid Arguments:
## #1: full = OH-Konfiguration ersetzen inkl. JSONDB (UI u.a.)
##     codeonly = nur things/items/rules ersetzen
##
upgrade_ems() {
  local tempdir
  local temp
  local fullpkg=https://storm.house/download/initialConfig.zip
  local updateonly=https://storm.house/download/latestUpdate.zip
  local introText="WICHTIGER HINWEIS\\n\\nWenn Sie eigene Änderungen auf der Ebene von openHAB vorgenommen haben (der \"orangene\" Teil der Benutzeroberfläche), dann können diese beim Update verloren gehen.\\nIhre Einstellungen und historischen Daten bleiben erhalten.\\nWebseiten (pages), Things und Items können Sie über den \"Code\"-Reiter kopieren und als Datei mit der Endung .yaml abspeichern. Die Widgets finden Sie unter \"Entwickler Tools\". \\nVor dem Update wird ein Backup der aktuellen Konfiguration erstellt. Sollten Sie das Upgrade rückgängig machen wollen, können Sie jederzeit über den Menüpunkt 51 die Konfiguration des EMS von vor dem Update wieder einspielen."

  tempdir="$(mktemp -d "${TMPDIR:-/tmp}"/updatedir.XXXXX)"
  temp="$(mktemp "${tempdir:-/tmp}"/updatefile.XXXXX)"
  backup_openhab_config

  # user credentials retten
  cp "${OPENHAB_USERDATA:-/var/lib/openhab}/jsondb/users.json" "${tempdir}/"
  # Settings retten
  cp -rp "${OPENHAB_USERDATA:-/var/lib/openhab}/persistence/mapdb" "${tempdir}/"

  # Abfrage ob Voll- oder Teilimport mit Warnung dass eigene Änderungen überschrieben werden
  mode=${1}
  if [[ -n "$INTERACTIVE" ]]; then
    if ! whiptail --title "EMS komplettes Update" --yes-button "EMS-Config überschreiben" --cancel-button "Abbrechen" --defaultno --yesno "$introText" 19 80; then echo "CANCELED"; return 1; fi
    mode=full
  fi

  if [[ "$mode" == "full" ]]; then
    if ! cond_redirect wget -nv -O "$temp" "$fullpkg"; then echo "FAILED (download EMS package)"; rm -f "$temp"; return 1; fi
    restore_openhab_config "$temp"
  else
    if ! cond_redirect wget -nv -O "$temp" "$updateonly"; then echo "FAILED (download EMS patch)"; rm -f "$temp"; return 1; fi
    ( cd /etc/openhab || return 1
    ln -sf . conf
    unzip -o "$temp" conf/things\* conf/items\* conf/rules\* conf/transform\* conf/yaml\* conf/html\* conf/scripts\*
    rm -f conf )
  fi

  # user credentials und Settings zurückspielen
  cp "${tempdir}/users.json" "${OPENHAB_USERDATA:-/var/lib/openhab}/jsondb/"
  cp -rp "${tempdir}/mapdb" "${OPENHAB_USERDATA:-/var/lib/openhab}/persistence/"
  cp "${includesDir}/*.persist" "${OPENHAB_USERDATA:-/var/lib/openhab}/persistence/"
  if [[ -d /opt/zram/persistence.bind/mapdb ]]; then
    cp -rp "${tempdir}/mapdb" /opt/zram/persistence.bind/
  fi

  install_extras
  # shellcheck disable=SC2154
  install_evcc "install" "${evccpkgversion}"
  permissions_corrections   # sicherheitshalber falls Dateien durch git nicht mehr openhab gehören

  if [[ -n "$INTERACTIVE" ]]; then
    whiptail --title "EMS update erfolgreich" --msgbox "Das storm.house Energie Management System ist jetzt auf dem neuesten Stand." 8 80
  fi

  echo "OK"
  rm -rf "${tempdir}"
}


##    finalize_setup
##
finalize_setup() {
  #local serviceTargetDir="/etc/systemd/system"
  local includesDir="${BASEDIR:-/opt/openhabian}/includes"


  # shellcheck disable=SC2155
  local evccuser="$(systemctl show -pUser evcc | cut -d= -f2)"
  # shellcheck disable=SC2155
  local evccdir=$(eval echo "~${evccuser:-${username:-openhabian}}")
  local oldYaml="${OPENHAB_USERDATA:-/var/lib/openhab}/evcc.yaml"
  local passwdCommand="/usr/bin/ssh -p 8101 -o StrictHostKeyChecking=no -i /var/lib/openhab/etc/openhab_rsa openhab@localhost users changePassword admin ${userpw:-admin}"
  local passwdCommand2="/usr/bin/ssh -p 8101 -o StrictHostKeyChecking=no -i /var/lib/openhab/etc/openhab_rsa openhab@localhost users add demo demo user"


  rm -f "${oldYaml}"	# um Verwechslungen vorzubeugen
  ln -s "${evccdir}/evcc.yaml" "${oldYaml}"
  cond_redirect chmod g+w "$evccdir"

  # Pakete dürfen beim apt upgrade nicht auf die neuesten Versionen aktualisiert werden
  cond_redirect apt-mark hold openhab openhab-addons evcc

  # shellcheck disable=SC2046
  cond_redirect $(${passwdCommand})
  # shellcheck disable=SC2046
  cond_redirect $(${passwdCommand2})

  # lc Lizenzgedöns abgelöst durch Lizenzschlüssel
  #if ! cond_redirect install -m 644 -t "${serviceTargetDir}" "${includesDir}"/generic/lc.timer; then rm -f "$serviceTargetDir"/lc.{service,timer}; echo "FAILED (setup lc)"; return 1; fi
  #if ! cond_redirect install -m 644 -t "${serviceTargetDir}" "${includesDir}"/generic/lc.service; then rm -f "$serviceTargetDir"/lc.{service,timer}; echo "FAILED (setup lc)"; return 1; fi
  #if ! cond_redirect install -m 755 "${includesDir}/generic/lc" /usr/local/sbin; then echo "FAILED (install lc)"; fi
  if ! cond_redirect ln -s /usr/bin/openssl /usr/local/sbin/openssl11; then echo "FAILED (link openssl binary)"; fi
  if ! cond_redirect systemctl -q daemon-reload; then echo "FAILED (daemon-reload)"; return 1; fi
  if ! cond_redirect systemctl enable --now lc.timer lc.service; then echo "FAILED (enable timed lc start)"; fi
}


##    set_lic(String state)
##
set_lic() {
  curl -X POST --header "Content-Type: text/plain" --header "Accept: application/json" -d "$1" "http://localhost:8080/rest/items/LizenzStatus"
}


##    ems_lic(String enable)
##
## * enable|disable
##
ems_lic() {
  local disablerTimer=lcban
  local disableCommand="/usr/bin/ssh -p 8101 -o StrictHostKeyChecking=no -i /var/lib/openhab/etc/openhab_rsa openhab@localhost bundle:stop org.openhab.binding.modbus"
  local enableCommand="/usr/bin/ssh -p 8101 -o StrictHostKeyChecking=no -i /var/lib/openhab/etc/openhab_rsa openhab@localhost bundle:start org.openhab.binding.modbus"
  local gracePeriod=$((30 * 86400))
  gracePeriod=60


  if [[ $1 == "enable" ]]; then
    echo "Korrekte Lizenz, aktiviere ..."
    set_lic "lizensiert"
    # shellcheck disable=SC2046
    cond_redirect $(${enableCommand})
    cond_redirect systemctl stop ${disablerTimer}
  else
    echo "Falsche Lizenz, deaktiviere ..."
    set_lic "DEAKTIVIERT - keine Lizenz"
    # shellcheck disable=SC2086
    cond_redirect systemd-run --unit ${disablerTimer} --on-active=${gracePeriod} --timer-property=AccuracySec=100ms ${disableCommand}
  fi

  # da sonst lc.service fehlschlägt, wenn der letzte Befehl fehlschlägt (passiert meist beim Stoppen von lcban.service weil der nicht immer existiert)
  return 0
}


## Decodes license key
## valid arguments: encoded license string
## returns decoded license string
##
setup_license() {
  local pubkey=/opt/openhabian/includes/license-public_key.pem
  local tmp1=/tmp/sign.bin
  local tmp2=/tmp/sign.verification
  local encoded_string="$1"
  local license_string="$2"
  if [ -z "$encoded_string" ] ; then
    echo "Error: Both encoded string and password are required for decoding."
    return 1
  fi

  base64 -d <<< "$encoded_string" > $tmp1
  echo -n "$license_string" > $tmp2
  #decoded=$(openssl dgst -sha256 -verify /opt/openhabian/includes/licensepublic_key.pem -signature /tmp/sign.bin /tmp/sign.verification)
  decoded=$(openssl dgst -sha256 -verify ${pubkey} -signature ${tmp1} ${tmp2})

  # shellcheck disable=SC2181
  if [ $? -ne 0 ]; then
    echo "Error: Decryption failed. Incorrect password or corrupted data."
    return 1
  fi
  echo "$decoded"

  rm -f $tmp1 $tmp2
}

